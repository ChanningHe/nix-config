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
    common/optional/browsers
    common/optional/desktops
    # common/optional/comms
    common/optional/media
    common/optional/llm-agents.nix
    # uncommit to auto add ssh-private-key && age user key
    # common/optional/sops.nix
  ];

  # Matched by make/model/serial (see `niri msg outputs`) so it survives a port change.
  # VRR is unavailable over HDMI on this NVIDIA card; it needs DisplayPort.
  programs.niri.settings.outputs."Beihai Century Joint Innovation Technology Co.,Ltd P275MV PLUS 0000000000000" =
    {
      mode = {
        width = 3840;
        height = 2160;
        refresh = 160.0;
      };
      scale = 1.5;
    };

  sshClients.enableAll = true;
}
