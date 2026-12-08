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
    # common/optional/browsers
    # common/optional/desktops
    # common/optional/comms
    # common/optional/media

    # uncommit to auto add ssh-private-key && age user key
    # common/optional/sops.nix
    common/optional/rex.nix
  ];

  home.sessionVariables = {
    DOCKER_DATA = "/mnt/rpool/configData/DockerConfig/DOCKER_DATA";
  };

  # SSH Clients Configuration
  # Enable specific SSH hosts from nix-secrets
  #sshClients.enabledHosts = [ "Host1" "Host2" ];
}
