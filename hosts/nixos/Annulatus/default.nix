{
  inputs,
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
    # ========== Disk Layout & Bootloader ==========
    #
    (lib.custom.bootDiskLayout inputs {
      layout = "zfs";
      disk = "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1";
    })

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
      "hosts/common/users/rl-man"
      #
      # ========== Optional Configs ==========
      #
      "hosts/common/optional/system/no-firewall.nix"
      "hosts/common/optional/system/ip-forward.nix"
      "hosts/common/optional/system/qemu-guest.nix"
      "hosts/common/optional/services/attic.nix"
      "hosts/common/optional/network-storage.nix"
      # rdma config
      "hosts/common/optional/system/rdma/nfs-client.nix"
      "hosts/common/optional/system/rdma/vf-promisc.nix"
      "hosts/common/optional/system/rdma/roce.nix"
      # exporter
      "hosts/common/optional/services/rdma-exporter.nix"
      "hosts/common/optional/services/node-exporter.nix"
      # container services
      "hosts/common/optional/services/komodo-periphery.nix"
      "hosts/common/optional/services/docker.nix"
      # zfs snapshots
      "hosts/common/optional/services/znapzend.nix"
    ])
  ];

  #
  # ========== Host Specification ==========
  #

  hostSpec = {
    hostName = "Annulatus";
    scaling = lib.mkForce "1";
    # loadUserAgeKey = true;
  };

  #
  # ========== Host Network ==========
  #
  networking = {
    hostId = "15b9f89f";
    nameservers = hostNetwork.dns;
  };

  # systemd-networkd
  systemd.network = {
    enable = true;
    networks = {
      "10-wired" = {
        matchConfig.Name = "enp1s0";
        networkConfig = {
          Address = [
            "${hostNetwork.ip4}/24"
            "${hostNetwork.ip6}/64"
          ];
          Gateway = [
            "${hostNetwork.gateway4}"
            "${hostNetwork.gateway6}"
          ];
          DHCP = "no";
          IPv6AcceptRA = false;
        };
      };
    };
  };

  #
  # ========== Filesystem ==========
  #
  disko.devices = {
    # sda (old root) already carries the default disk-main-EFI partlabel
    disk.main.content.partitions.ESP.label = "rpool-EFI";
    zpool.rpool = {
      rootFsOptions.compression = "lz4";
      # Native mountpoint: child datasets inherit /mnt/rpool/configData/<name>
      datasets.configData = {
        type = "zfs_fs";
        mountpoint = "/mnt/rpool/configData";
        options.mountpoint = "/mnt/rpool/configData";
      };
    };
  };

  # PVE NVRAM entries are not reliable; boot via the removable fallback path
  boot.loader.grub.efiInstallAsRemovable = lib.mkForce true;
  boot.loader.efi.canTouchEfiVariables = lib.mkForce false;

  # The PVE host ARC already caches data (primarycache=metadata in the layout)
  boot.kernelParams = [ "zfs.zfs_arc_max=2147483648" ];

  # zfs-mount.service failing does not fail local-fs.target; keep docker off
  # empty child-dataset mountpoints
  systemd.services.docker = {
    after = [ "zfs-mount.service" ];
    requires = [ "zfs-mount.service" ];
  };
  # Requires= propagates restarts: a zfs upgrade must not bounce every container
  systemd.services.zfs-mount.restartIfChanged = false;

  # https://wiki.nixos.org/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "25.05";
}
