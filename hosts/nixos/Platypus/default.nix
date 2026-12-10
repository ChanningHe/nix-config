{
  inputs,
  lib,
  pkgs,
  config,
  ...
}:
let
  hostNetwork = config.hostSpec.networkInfo.hosts.${config.hostSpec.hostName};
  grubTheme = pkgs.sleek-grub-theme.override {
    withStyle = "dark";
    withBanner = "NixOS :: Platypus";
  };
in
{
  imports = lib.flatten [
    #
    # ========== Hardware ==========
    #
    ./hardware-configuration.nix
    #inputs.hardware.nixosModules.common-cpu-amd
    inputs.hardware.nixosModules.common-cpu-intel
    inputs.hardware.nixosModules.common-gpu-nvidia
    #inputs.hardware.nixosModules.common-gpu-intel
    inputs.hardware.nixosModules.common-pc-ssd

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

      #
      # ========== Non-Primary Users to Create ==========
      #
      "hosts/common/optional/system/no-firewall.nix"
      "hosts/common/optional/system/ip-forward.nix"
      "hosts/common/optional/services/attic.nix"
      "hosts/common/optional/services/docker.nix"
      "hosts/common/optional/services/bootvine.nix"
      #
      # ========== Optional Configs ==========
      #
      "hosts/common/optional/desktop"
      "hosts/common/optional/steam.nix"
      "hosts/common/optional/audio.nix"
      "hosts/common/optional/system/numtide-cache.nix"
    ])
  ];

  #
  # ========== Host Specification ==========
  #

  hostSpec = {
    hostName = "Platypus";
    scaling = lib.mkForce "1";
    # loadUserAgeKey = true;
  };

  #
  # ========== Host Network ==========
  #
  networking = {
    hostId = "424e1708";
    nameservers = hostNetwork.dns;
  };

  # systemd-networkd
  systemd.network = {
    enable = true;
    networks = {
      "10-wired" = {
        matchConfig =
          if (hostNetwork.mac or null) != null then
            {
              MACAddress = hostNetwork.mac;
              Type = "ether";
            }
          else
            { Name = hostNetwork.interface or "eth0"; };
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

  # ── NVIDIA (desktop discrete GPU, no PRIME/Optimus) ──
  hardware.nvidia = {
    open = true;
    prime.offload.enable = false;
    prime.sync.enable = false;
    modesetting.enable = true;
    powerManagement.enable = true;
  };

  # Without this niri keeps ~1 GiB of VRAM in the driver's free buffer pool.
  # https://github.com/YaLTeR/niri/wiki/Nvidia
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json".text =
    builtins.toJSON {
      rules = [
        {
          pattern = {
            feature = "procname";
            matches = "niri";
          };
          profile = "Limit Free Buffer Pool On Wayland Compositors";
        }
      ];
      profiles = [
        {
          name = "Limit Free Buffer Pool On Wayland Compositors";
          settings = [
            {
              key = "GLVidHeapReuseRatio";
              value = 0;
            }
          ];
        }
      ];
    };

  # DDC/CI brightness for the external monitor (noctalia drives ddcutil)
  hardware.i2c.enable = true;
  environment.systemPackages = [ pkgs.ddcutil ];

  # Windows keeps the RTC in local time
  time.hardwareClockInLocalTime = true;

  zramSwap.enable = true;
  services.zfs.autoScrub.enable = true;

  boot.zfs.forceImportRoot = false;

  boot.loader = {
    timeout = 60;
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot";
    };
    grub = {
      enable = true;
      devices = [ "nodev" ];
      efiSupport = true;

      # 4K display: large font for readability
      fontSize = 36;
      gfxmodeEfi = "1920x1080,auto";
      theme = grubTheme;

      extraEntries = ''
        menuentry "Windows11" --class windows --class os {
          insmod part_gpt
          insmod fat
          insmod search_fs_uuid
          insmod chain
          search --fs-uuid --set=root 1659-E65B
          chainloader /EFI/Microsoft/Boot/bootmgfw.efi
        }
      '';
    };
  };

  # https://wiki.nixos.org/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "25.11";
}
