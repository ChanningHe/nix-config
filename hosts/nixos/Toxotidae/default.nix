{
  lib,
  config,
  ...
}:
let
  hostNetwork = config.hostSpec.networkInfo.hosts.${config.hostSpec.hostName};
in
{
  imports = lib.flatten [
    #
    # ========== Hardware ==========
    #
    ./hardware-configuration.nix
    #inputs.hardware.nixosModules.common-cpu-amd
    #inputs.hardware.nixosModules.common-cpu-intel
    #inputs.hardware.nixosModules.common-gpu-nvidia
    #inputs.hardware.nixosModules.common-gpu-intel
    #inputs.hardware.nixosModules.common-pc-ssd

    #
    # ========== Disk Layout ==========
    #
    #inputs.disko.nixosModules.disko

    #
    # ========== Misc Inputs ==========
    #

    (map lib.custom.relativeToRoot [
      #
      # ========== Required Configs ==========
      #
      "hosts/common/core"
      "hosts/common/optional/system/nix-ld.nix"

      #========== Boot Configs ==========
      "hosts/common/optional/system/systemd-boot.nix"
      #
      # ========== Non-Primary Users to Create ==========
      #
      "hosts/common/optional/system/no-firewall.nix"

      #
      # ========== Optional Configs ==========
      #
      "hosts/common/optional/services/attic.nix"
      "hosts/common/optional/services/nix-builder.nix"
      "hosts/common/optional/system/qemu-guest.nix"
      "hosts/common/optional/network-storage.nix"
      "hosts/common/optional/services/docker.nix"
      "hosts/common/optional/tape.nix"
      "hosts/common/optional/services/hermes-agent.nix"
      "hosts/common/optional/services/rex-server.nix"
      "hosts/common/optional/services/nixbot.nix"
      "hosts/common/optional/system/numtide-cache.nix"
    ])
  ];

  #
  # ========== Host Specification ==========
  #

  hostSpec = {
    hostName = "Toxotidae";
    scaling = lib.mkForce "1";
    # loadUserAgeKey = true;
  };

  #
  # ========== Host Network ==========
  #
  networking = {
    hostId = "b32450ab";
    nameservers = hostNetwork.dns;
  };

  # systemd-networkd
  systemd.network = {
    enable = true;
    networks = {
      "10-wired" = {
        #matchConfig.Name = "ens18";
        matchConfig.MACAddress = " bc:24:11:4a:16:05";
        matchConfig.Type = "ether";
        networkConfig = {
          Address = [
            "${hostNetwork.ip4}/24"
            #"${hostNetwork.ip6}/64"
          ];
          Gateway = [
            "${hostNetwork.gateway4}"
            #"${hostNetwork.gateway6}"
          ];
          DHCP = "no";
          IPv6AcceptRA = true;
        };
      };
    };
  };

  # https://wiki.nixos.org/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "25.05";
}
