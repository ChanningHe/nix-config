# Notes

## NixOS

### Live installer image
```
nix build --impure .#nixosConfigurations.iso.config.system.build.isoImage
# or
# just iso
```

## Add New Hosts

See [spawn.md](spawn.md).

## Manual

### NixOS
Activate the dev shell
```bash
nix develop --extra-experimental-features "nix-command flakes"
```

Switch to a specific host
```bash
nixos-rebuild switch --flake .#HostName
```

Create a hashed password
```bash
mkpasswd -s
```


### Darwin


Load the ssh-agent for nix-secrets
```bash
eval "$(ssh-agent -s)"
$(brew --prefix)/bin/ssh-add ~/.ssh/ssh-key
```

Download nix-darwin and rebuild the system (`<release>` matches the nix-darwin input in `flake.nix`)
```bash
sudo nix run nix-darwin/nix-darwin-<release>#darwin-rebuild --extra-experimental-features "nix-command flakes" -- switch --flake .#$(scutil --get LocalHostName)
```

Rebuild the system with darwin-rebuild
```bash
sudo darwin-rebuild switch --flake .#$HOSTNAME
```


## Host age keys

NixOS hosts decrypt `nix-secrets` with their own age key. Inside `nix develop`,
`just host-age-key <command> <Host>` creates, installs and rotates it; run
`scripts/host-age-key.sh` without arguments for the order of steps.

## Unpushed nix-secrets

Builds take `nix-secrets` from GitHub (`flake.nix`), so local edits in
`../nix-secrets` are ignored until pushed. To try them first, override the input:

```bash
just switch --override-input nix-secrets ../nix-secrets
just deploy Toxotidae -- --override-input nix-secrets ../nix-secrets
```

The checkout is read as a git repo: uncommitted edits to tracked files count,
new files need `git add`. `flake.lock` is untouched; after pushing, run
`just update-nix-secrets` as usual. Offline, `nix flake update nix-secrets` warns
and keeps the locked version, so `just switch` still works.

## Reset Nvidia
```
sudo systemctl stop nvidia-vgpu-mgr nvidia-vgpud
sudo modprobe -r nvidia_vgpu_vfio nvidia
echo 1 | sudo tee /sys/bus/pci/devices/${pci id}/reset
sudo modprobe nvidia && sudo modprobe nvidia_vgpu_vfio && sudo systemctl start nvidia-vgpud nvidia-vgpu-mgr
```
