SOPS_FILE := "../nix-secrets/.sops.yaml"

# Define path to helpers
export HELPERS_PATH := justfile_directory() + "/scripts/helpers.sh"

# default recipe to display help information
default:
    @just --list --unsorted

# Update commonly changing flakes and prep for a rebuild
[private]
rebuild-pre: update-nix-secrets
    @git add --intent-to-add .

# Run a flake check on the config and installer
[group('build')]
check *ARGS:
    nix flake check --keep-going --show-trace {{ ARGS }}

# Build and activate the current host; ARGS go to nh (--ask, --diff full, -H host, --option eval-cache false, --override-input nix-secrets ../nix-secrets)
[group('build')]
switch *ARGS: rebuild-pre && check-sops
    scripts/rebuild.sh switch {{ ARGS }}

# Build the current host without activating it; ARGS go to nh
[group('build')]
build *ARGS: rebuild-pre
    scripts/rebuild.sh build {{ ARGS }}

# Build and preview what activation would change, without applying it
[group('build')]
[linux]
dry *ARGS: rebuild-pre
    scripts/rebuild.sh dry-activate {{ ARGS }}

# Activate the generic standalone home-manager profile (any Linux host with nix)
[group('build')]
home:
    nix run .#home-manager -- switch --flake .#channinghe@$(nix config show system) -b bk

# Reboot into the current system profile via kexec, skipping firmware and bootloader
[group('build')]
[linux]
kexec:
    #!/usr/bin/env bash
    set -euo pipefail
    [ -e /etc/NIXOS ] || { echo "kexec: NixOS only" >&2; exit 1; }
    kver() { local d; d=$(dirname "$(readlink -f "$1/kernel")"); echo "${d#*-}"; }
    echo "booted: $(kver /run/booted-system)"
    echo "target: $(kver /nix/var/nix/profiles/system) ($(readlink /nix/var/nix/profiles/system))"
    read -rp "kexec now? [y/N] " ans
    [[ $ans == [yY] ]] || exit 0
    # Drop any stale load so prepare-kexec doesn't skip the new profile
    sudo kexec --unload
    sudo systemctl start prepare-kexec.service
    sudo systemctl kexec

# Deploy existing NixOS hosts via deploy-rs (auto-rollback): just deploy A [B...] [--deploy-rs-flags]
[group('deploy')]
deploy hostname *ARGS:
    scripts/deploy-rs.sh {{ hostname }} {{ ARGS }}

# Deploy every reachable node: attic cache host first, then the rest as one batch
[group('deploy')]
deploy-all *ARGS: rebuild-pre
    scripts/deploy-rs.sh --all {{ ARGS }}

# Provision a NixOS host end to end (idempotent, resumable). See scripts/spawn.sh
[group('deploy')]
spawn hostname *ARGS:
    scripts/spawn.sh {{ hostname }} {{ ARGS }}

# Generate facter.json for the current host into hosts/nixos/$(hostname)/facter.json
[group('deploy')]
facter:
    #!/usr/bin/env bash
    set -euo pipefail
    dest="hosts/nixos/$(hostname)/facter.json"
    sudo nix run --option experimental-features "nix-command flakes" nixpkgs#nixos-facter -- -o "$dest"
    sudo chown "$(id -u):$(id -g)" "$dest"
    echo "Wrote $dest"

# Copy all the config files to the remote host
[group('deploy')]
sync USER HOST PATH:
    rsync -av --filter=':- .gitignore' -e "ssh -l {{ USER }} -oport=22" . {{ USER }}@{{ HOST }}:{{ PATH }}/nix-config

# Update the flake
[group('update')]
update:
    nix flake update

# Update the nix-secrets input to the head of its remote
[group('update')]
update-nix-secrets:
    nix flake update nix-secrets

# Fast-forward to the lock bump CI pushed to flake-update; check its nixbot build first
[group('update')]
update-merge:
    git fetch origin flake-update
    @[ "$(git diff --name-only HEAD...origin/flake-update)" = "flake.lock" ] || { echo "nothing to merge, or flake-update changes more than flake.lock" >&2; exit 1; }
    git merge --ff-only origin/flake-update

# Git diff the entire repo except for flake.lock
[group('git')]
diff:
    git diff ':!flake.lock'

# Discard all local changes and reset to origin/master
[confirm("Discard all local changes and reset to origin/master?")]
[group('git')]
reset-repo:
    git fetch origin && git reset --hard origin/master

# Check if sops-nix activated successfully
[group('sops')]
check-sops:
    scripts/check-sops.sh

# Generate a new age key
[group('sops')]
age-key:
    nix-shell -p age --run "age-keygen"

# Re-encrypt secrets/*.yaml in nix-secrets to the creation rules keys, with new data keys
[group('sops')]
rekey:
    cd ../nix-secrets && for file in secrets/*.yaml; do sops updatekeys -y "$file" && sops rotate -i "$file" || exit 1; done
    @echo "Rekey complete. Remember to commit and push nix-secrets."

# Update an age key anchor or add a new one (FIELD: hosts | users)
[group('sops')]
sops-update-age-key FIELD KEYNAME KEY:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_update_age_key "{{ FIELD }}" "{{ KEYNAME }}" "{{ KEY }}"

# Add the host and user keys to the creation rules for shared.yaml and <host>.yaml
[group('sops')]
sops-add-creation-rules USER HOST:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_add_creation_rules "{{ USER }}" "{{ HOST }}"

# Manage the age key a host decrypts nix-secrets with (COMMAND: new | install | rotate | prune)
[group('sops')]
host-age-key COMMAND HOST:
    scripts/host-age-key.sh {{ COMMAND }} {{ HOST }}

# Build an installer iso (SYSTEM: x86_64-linux | aarch64-linux) and symlink it as latest.iso for qemu
[group('iso')]
iso SYSTEM="x86_64-linux":
    # If we dont remove this folder, libvirtd VM doesnt run with the new iso...
    rm -rf result
    NIXOS_ISO_SYSTEM={{ SYSTEM }} nix build --impure .#nixosConfigurations.iso.config.system.build.isoImage && ln -sf result/iso/*.iso latest.iso

# Install the latest x86_64 iso to a flash drive
[group('iso')]
iso-install DRIVE: iso
    sudo dd if=latest.iso of={{ DRIVE }} bs=4M status=progress oflag=sync

# Push the entire local Nix store to Attic cache
[group('attic')]
attic-push:
    #!/usr/bin/env bash
    echo "Pushing all local store paths to homielab cache..."
    nix path-info --all | grep -v '\.drv$' | xargs attic push --ignore-upstream-cache-filter homielab

# Push specific store paths to Attic cache
[group('attic')]
attic-push-path PATHS:
    attic push --ignore-upstream-cache-filter homielab {{ PATHS }}
