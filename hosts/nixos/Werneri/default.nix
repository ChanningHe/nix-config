{ inputs, lib, ... }:
let
  inherit (inputs) aurora;
in
{
  imports = lib.flatten [
    #
    # ========== Hardware ==========
    #
    aurora.inputs.apple-silicon.nixosModules.default
    aurora.nixosModules.default
    aurora.nixosModules.image
    aurora.nixosModules.installed

    (map lib.custom.relativeToRoot [
      #
      # ========== Required Configs ==========
      #
      "hosts/common/core"
      "hosts/common/optional/system/nix-ld.nix"

      #
      # ========== Optional Configs ==========
      #
      "hosts/common/optional/desktop"
    ])
  ];

  # Aurora's packages must be in place before our own overlay builds on them
  nixpkgs.overlays = lib.mkBefore [
    aurora.inputs.apple-silicon.overlays.default
    aurora.overlays.default
  ];

  #
  # ========== Host Specification ==========
  #
  hostSpec = {
    hostName = "Werneri";
    wifi = true;
    isMobile = true;
  };

  #
  # ========== Aurora ==========
  #
  aurora = {
    # Also selects the filesystem UUIDs: must match the image chosen in the installer
    desktop = "gnome";
    gnomeInitialSetup.enable = false;
    firstboot.passwordHooks = false;
    openssh.startAtBoot = true;
    update.flake = "/home/channinghe/nix-src/nix-config#Werneri";
  };

  #
  # ========== Host Network ==========
  #
  # Roaming laptop: core turns both off in favour of static systemd-networkd
  networking.networkmanager.enable = lib.mkForce true;
  services.resolved.enable = lib.mkForce true;

  # https://wiki.nixos.org/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "26.05";
}
