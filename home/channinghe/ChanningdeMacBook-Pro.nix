#NOTE(starter): Unlike the host-level host files that are structured as `nix-config/hosts/[platform]/[hostname]/default.nix`
# the corresponding home-level files are housed in each user's home-level config directory. This allows you to customize
# user-specific, home-manager configurations on a per user basis. The `home/common/optional/foo` configs, along with
# `home/common/core` allow you to import the specific home-manager configs you want for each host
{ ... }:
{
  imports = [
    #
    # ========== Required Configs ==========
    #
    common/core
    common/optional/dev.nix
    common/optional/zsh.nix
    common/optional/fonts.nix

    #
    # ========== Host-specific Optional Configs ==========
    #
    # FIXME(starter): add or remove any optional config directories or files here
    # common/optional/browsers
    # common/optional/desktops
    # common/optional/comms
    # common/optional/media
    common/optional/darwin/ssh-client.nix
    common/optional/shunt.nix
    common/optional/rex.nix
    # uncommit to auto add ssh-private-key && age user key
    # common/optional/sops.nix
  ];

  home.sessionPath = [
    "$HOME/.bun/bin"
  ];

  home.sessionVariables.NH_FLAKE = "/Volumes/Code/nix-src/nix-config";

  nix = {
    # # ===== Darwin Local Nix Linux Builder Configuration ===== #
    # linux-builder = {
    #   enable = true;
    #   ephemeral = true;
    #   maxJobs = 4;
    #   config = {
    #     virtualisation = {
    #       darwin-builder = {
    #         # 40GB disk size
    #         diskSize = 40 * 1024;
    #         # 12GB memory size
    #         memorySize = 12 * 1024;
    #       };
    #       cores = 8;
    #     };
    #   };
    # };

    # ===== Nix Remote Builders Configuration ===== #
    distributedBuilds = true;
    buildMachines = [
      {
        hostName = "Poecilia";
        systems = [ "x86_64-linux" ];
        sshUser = "channinghe";
        sshKey = "/Users/channinghe/.ssh/hl-intrl";
        maxJobs = 4;
        speedFactor = 2;
        supportedFeatures = [
          "nixos-test"
          "benchmark"
          "big-parallel"
          "kvm"
        ];
      }
      {
        hostName = "Toxotidae";
        systems = [ "x86_64-linux" ];
        sshUser = "channinghe";
        sshKey = "/Users/channinghe/.ssh/hl-intrl";
        protocol = "ssh-ng";
        maxJobs = 8;
        speedFactor = 8;
        supportedFeatures = [
          "nixos-test"
          "benchmark"
          "big-parallel"
          "kvm"
        ];
      }
    ];
  };
}
