# Remote build access for the Mac. The key logs in as nix-ssh, which can only
# run `nix-store --serve`. Keep protocol = "ssh": with ssh-ng a trusted user can
# change any daemon setting, which amounts to root.
{ lib, ... }:
{
  nix.sshServe = {
    enable = true;
    protocol = "ssh";
    write = true;
    # Builders only accept input-addressed derivations from trusted users
    trusted = true;
    keys = [ "restrict ${lib.trim (builtins.readFile ./nix-builder.pub)}" ];
  };
}
