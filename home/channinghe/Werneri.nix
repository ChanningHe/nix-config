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
  ];

  sshClients.enableAll = true;
}
