# aarch64-darwin builds on this host via an ephemeral macOS VM per derivation
{ inputs, ... }:
{
  imports = [ inputs.nix-orchard.nixosModules.default ];

  services.nix-orchard = {
    enable = true;
    acceptAppleLicense = true;
  };
}
