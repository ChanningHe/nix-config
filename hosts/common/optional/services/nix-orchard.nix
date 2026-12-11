# aarch64-darwin builds on this host via an ephemeral macOS VM per derivation
{ inputs, config, ... }:
{
  imports = [ inputs.nix-orchard.nixosModules.default ];

  services.nix-orchard = {
    enable = true;
    acceptAppleLicense = true;
  };

  # control.sock is 0660 nix-orchard:nix-orchard; lets `orchard status` run without sudo
  users.users.${config.hostSpec.username}.extraGroups = [ "nix-orchard" ];
}
