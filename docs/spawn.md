# spawn — provision a NixOS host

`scripts/spawn.sh` (alias `just spawn`) takes a NixOS host from nothing to its
final system. It is **state-driven**: it probes the repo and the target,
computes what is still missing, shows a plan, and runs only those steps. Re-run
it after a failure and it resumes; re-run it on a finished host and it does
nothing.

Flags and examples: `scripts/spawn.sh --help` (the authoritative list).

## Steps

| Step | Does |
|------|------|
| `scaffold` | Host config from the template (system host dir, home file, network entry), disk layout and hostId; `git add`s the new files. |
| `secrets` | Writes what `secrets/<Host>.yaml` still lacks: the host age key (via [`host-age-key.sh`](../scripts/host-age-key.sh)), the SSH host key, the user's password. Existing entries are kept. |
| `disk` | Over SSH, picks the most stable disk alias and the primary NIC MAC and back-fills them into the config. |
| `install` | `nixos-anywhere`: disko + nixos-facter + install + reboot, using the **full** host config. |

Install builds the real `.#<host>`, so the rebooted machine is already final;
there is no deploy step. Later updates go through `just deploy <host>`.

`--only`, `--from` and `--skip` override the computed plan; `--dry-run` prints
it without acting.

## State detection

The target is classified over SSH, and the plan follows from it:

| State | Meaning | Effect |
|-------|---------|--------|
| `UNREACHABLE` | SSH down | disk/install error out |
| `NON_NIXOS` | generic Linux | install kexecs into an installer first |
| `INSTALLER` | running a NixOS installer | install proceeds directly |
| `INSTALLED_THIS` | already this host | install is skipped |
| `INSTALLED_OTHER` | installed as another host | asks before wiping |

The plan is shown once, `terraform plan`/`apply` style, before anything runs.
Run it inside `nix develop` (it needs sops, yq, age, …).

## Why it is thin

- **Disk layout** comes from `lib.custom.bootDiskLayout`, a plain function the
  host's `imports` call. It returns the disko layout *and* the matching
  bootloader together, so a host cannot be installable but unbootable. It is a
  function rather than a config-driven module because choosing `imports` from
  `config` would recurse.
- **nixos-facter** replaces `hardware-configuration.nix`; `facter.json` is
  generated during install.
- **deploy-rs** (`deploy.nix`) only matters afterwards, for updates.

## Caveats

### Options

```
-d, --destination <ip>     Target IP (needed for disk/install)
--port <port>              SSH port (default 22)
-u, --user <name>          Target user (default channinghe)

--disk-layout <ext4|btrfs|zfs|zfs-mirror>     (else prompted)
--ip4 --gateway4 --dns --host-id              scaffold values (else prompted)

--build-strategy <no-external|no-remote|on-target>   where/how install builds
                           (default no-external: build local via ssh builders)

--only <step>              run a single step
--from <step>              run from this step to the end
--skip <step>              skip a step (repeatable)

-y, --yes                  no confirmation
--dry-run                  detect + print the plan only
--debug                    set -x
```

## Interaction (plan / apply)

spawn detects state, prints a plan, and asks once before doing anything —
like `terraform plan`/`apply`:

```
════════ spawn: Mola ════════
  repo:    scaffold ✗   secrets ✗   disk-pinned ✗   facter ✗
  target:  10.40.20.101   state = INSTALLER   ...
Plan:
  [run]  scaffold — host config from template
  [run]  secrets — host age key, ssh host key, user password -> sops
  [run]  disk — discover disk + NIC MAC, back-fill config
  [run]  install — nixos-anywhere ... (full config)  ⚠ WIPES DISK
Proceed with this plan? [y/N]
```

If [`gum`](https://github.com/charmbracelet/gum) is on `PATH`, prompts use it;
otherwise plain `read`. Run from inside `nix develop` (it needs sops, yq, jq,
age, etc.).

## Example: a fresh QEMU host (Mola)

1. Boot the target into a NixOS installer (any: the repo ISO, nixos-anywhere's,
   a kexec'd one). Note its IP.
2. Run the whole thing:
   ```bash
   just spawn Mola -d 10.40.20.101 --disk-layout ext4
   ```
   spawn scaffolds the config, writes secrets, discovers the disk (QEMU usually
   has no by-id → it picks by-path), then installs the full config with facter
   and reboots into the finished system.
3. `git add` the generated `hosts/nixos/Mola/` (incl. `facter.json`) and commit.

To re-run a single part: `just spawn Mola --only scaffold`, then inspect the
generated `hosts/nixos/Mola/default.nix`.

## Updating an existing host

deploy-rs nodes exist for every host (real IPs from nix-secrets), so spawn isn't
needed to *update* a host:

```bash
just deploy Toxotidae            # switch to the latest config, auto-rollback
just deploy-all                  # every reachable host, attic cache host first
```

[`scripts/deploy-rs.sh`](../scripts/deploy-rs.sh) probes each host's sshd
first (plain TCP, no auth): named hosts must be up, `deploy-all` skips the ones
that are down. Login is as root with hardware keys only, so each new SSH
connection costs a YubiKey touch.

## Nix pieces

spawn is thin because the heavy lifting is declarative:

- **disk `layout`** → the host's `imports` calls
  [`lib.custom.bootDiskLayout`](../lib/boot-disk.nix) (e.g.
  `lib.custom.bootDiskLayout inputs { layout = "ext4"; disk = "/dev/..."; }`), which
  returns the matching disko layout **and** bootloader (plus the device) together
  — so a host can't be "installable but unbootable". It's a plain function (not a
  config-driven module) to keep the layout out of the module fixpoint (choosing
  `imports` from `config.*` would infinite-recurse). Existing hosts that don't
  call it are unaffected.
- **nixos-facter** replaces `hardware-configuration.nix`. The host imports
  `facter.json` (generated during install); the disk layout comes from disko, so
  there is no "hardware config scanned from the installer" hazard.
- **deploy-rs** ([`deploy.nix`](../deploy.nix)) powers `just deploy <host>` for
  updating existing hosts (not used by spawn itself). The CLI is pinned via
  `nix run .#deploy` to match the activation it builds.

## Caveats / things to validate

- **Post-quantum ssh only for install**: it copies the host's private keys, so it
  stops if the target's sshd offers neither `mlkem768x25519` nor
  `sntrup761x25519`. Boot such a target into the NixOS installer first.
- **`facter.json` visibility**: it must be committed (or the tree dirty) for the
  flake build to see it. spawn `git add`s it after install.
- **x86_64-linux builds from a Mac** go through the configured remote builders.
- **magic-rollback** only catches connectivity loss at activation, not a config
  that fails to boot on the next reboot.
