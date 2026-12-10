SOPS_FILE := "../nix-secrets/.sops.yaml"

# Define path to helpers
export HELPERS_PATH := justfile_directory() + "/scripts/helpers.sh"

# default recipe to display help information
default:
    @just --list

# Update commonly changing flakes and prep for a rebuild
[private]
rebuild-pre: update-nix-secrets
    @git add --intent-to-add .

# Run post-rebuild checks, like if sops is running properly afterwards
[private]
rebuild-post: check-sops

# Run a flake check on the config and installer
check ARGS="":
    nix flake check --keep-going --show-trace {{ ARGS }}

# Build and activate the current host; ARGS go to nh (--ask, --diff full, -H host, --option eval-cache false)
switch *ARGS: rebuild-pre && rebuild-post
    scripts/rebuild.sh switch {{ ARGS }}

# Build the current host without activating it; ARGS go to nh
build *ARGS: rebuild-pre
    scripts/rebuild.sh build {{ ARGS }}

# Build and preview what activation would change, without applying it
[linux]
dry *ARGS: rebuild-pre
    scripts/rebuild.sh dry-activate {{ ARGS }}

# Switch and then run a flake check
switch-full: switch check

# Activate the generic standalone home-manager profile (any Linux host with nix)
home:
    nix run .#home-manager -- switch --flake .#channinghe@$(nix config show system) -b bk

# Update the flake
update:
    nix flake update

# Update flake inputs and then switch
switch-update: update switch

# Fast-forward to the lock bump CI pushed to flake-update; check its nixbot build first
update-merge:
    git fetch origin flake-update
    @[ "$(git diff --name-only HEAD...origin/flake-update)" = "flake.lock" ] || { echo "nothing to merge, or flake-update changes more than flake.lock" >&2; exit 1; }
    git merge --ff-only origin/flake-update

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

# Git diff there entire repo expcept for flake.lock
diff:
    git diff ':!flake.lock'

# Generate a new age key
age-key:
    nix-shell -p age --run "age-keygen"

# Check if sops-nix activated successfully
check-sops:
    scripts/check-sops.sh

# Provision a NixOS host end to end (idempotent, resumable). See scripts/spawn.sh
spawn hostname *ARGS:
    scripts/spawn.sh {{ hostname }} {{ ARGS }}

# Generate facter.json for the current host into hosts/nixos/$(hostname)/facter.json
facter:
    #!/usr/bin/env bash
    set -euo pipefail
    dest="hosts/nixos/$(hostname)/facter.json"
    sudo nix run --option experimental-features "nix-command flakes" nixpkgs#nixos-facter -- -o "$dest"
    sudo chown "$(id -u):$(id -g)" "$dest"
    echo "Wrote $dest"

# Deploy (update) an existing NixOS host via deploy-rs, with auto-rollback
deploy hostname *ARGS:
    nix run .#deploy -- --skip-checks .#{{ hostname }} {{ ARGS }}

# Host running the LAN attic cache; deploy-all handles it first, on its own
cache_host := "Annulatus"

# Deploy every node: cache host first, wait for attic, then the rest as one batch
deploy-all *ARGS: rebuild-pre
    nix run .#deploy -- --skip-checks .#{{ cache_host }} {{ ARGS }}
    scripts/wait-attic.sh {{ cache_host }}
    just deploy-others {{ ARGS }}

# Deploy every node except the cache host; a failure rolls back the whole batch
deploy-others *ARGS:
    nix run .#deploy -- --skip-checks --targets $(nix eval --raw .#deploy.nodes --apply 'ns: toString (map (n: ".#" + n) (builtins.filter (n: n != "{{ cache_host }}") (builtins.attrNames ns)))') {{ ARGS }}

# Update nix-secrets flake
update-nix-secrets:
    @[ -d ../nix-secrets ] && (cd ../nix-secrets && git fetch && (git rebase > /dev/null 2>&1 || true)) || true
    nix flake update nix-secrets

# Build an amd64 iso image for installing new systems and create a symlink for qemu usage
iso:
    # If we dont remove this folder, libvirtd VM doesnt run with the new iso...
    rm -rf result
    nix build .#nixosConfigurations.iso.config.system.build.isoImage && ln -sf result/iso/*.iso latest.iso

# Build an aarch64 iso image for installing new systems and create a symlink for qemu usage
iso-aarch64:
    # If we dont remove this folder, libvirtd VM doesnt run with the new iso...
    rm -rf result
    NIXOS_ISO_SYSTEM=aarch64-linux nix build --impure .#nixosConfigurations.iso.config.system.build.isoImage && ln -sf result/iso/*.iso latest.iso

# Install the latest iso to a flash drive
iso-install DRIVE: iso
    sudo dd if=$(eza --sort changed result/iso/*.iso | tail -n1) of={{ DRIVE }} bs=4M status=progress oflag=sync

# Copy all the config files to the remote host
sync USER HOST PATH:
    rsync -av --filter=':- .gitignore' -e "ssh -l {{ USER }} -oport=22" . {{ USER }}@{{ HOST }}:{{ PATH }}/nix-config

# Build on and switch a remote NixOS host with nh (no auto-rollback; see deploy)
build-host HOST *ARGS:
    nh os switch . -H {{ HOST }} --target-host {{ HOST }} --build-host {{ HOST }} --show-trace {{ ARGS }}

# Called by the rekey recipe
sops-rekey:
    cd ../nix-secrets && for file in $(ls secrets/*.yaml); do \
      sops updatekeys -y $file; \
    done

# Update all keys in secrets/*.yaml files in nix-secrets to match the creation rules keys
rekey: sops-rekey
    @echo "Rekey complete. Remember to commit and push nix-secrets."

# Update an age key anchor or add a new one
sops-update-age-key FIELD KEYNAME KEY:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_update_age_key {{ FIELD }} {{ KEYNAME }} {{ KEY }}

# Update an existing user age key anchor or add a new one
sops-update-user-age-key USER HOST KEY:
    just sops-update-age-key users {{ USER }}_{{ HOST }} {{ KEY }}

# Update an existing host age key anchor or add a new one
sops-update-host-age-key HOST KEY:
    just sops-update-age-key hosts {{ HOST }} {{ KEY }}

# Automatically create creation rules entries for a <host>.yaml file for host-specific secrets
sops-add-host-creation-rules USER HOST:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_add_host_creation_rules "{{ USER }}" "{{ HOST }}"

# Automatically create creation rules entries for a shared.yaml file for shared secrets
sops-add-shared-creation-rules USER HOST:
    #!/usr/bin/env bash
    source {{ HELPERS_PATH }}
    sops_add_shared_creation_rules "{{ USER }}" "{{ HOST }}"

# Automatically add the host and user keys to creation rules for shared.yaml and <host>.yaml
sops-add-creation-rules USER HOST:
    just sops-add-host-creation-rules {{ USER }} {{ HOST }} && \
    just sops-add-shared-creation-rules {{ USER }} {{ HOST }}

# Push the entire local Nix store to Attic cache
attic-push:
    #!/usr/bin/env bash
    echo "Pushing all local store paths to homielab cache..."
    nix path-info --all | grep -v '\.drv$' | xargs attic push --ignore-upstream-cache-filter homielab

# Push specific store paths to Attic cache
attic-push-path PATHS:
    attic push --ignore-upstream-cache-filter homielab {{ PATHS }}

reset-repo:
    git fetch origin && git reset --hard origin/master
