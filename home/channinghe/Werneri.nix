{ lib, pkgs, ... }:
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
    common/optional/llm-agents.nix
  ];

  # MacBook keyboard: brightness keys, and no Print key for the shared screenshot binds
  programs.niri.settings.binds = {
    "XF86MonBrightnessUp".action.spawn = [
      "noctalia"
      "msg"
      "brightness-up"
    ];
    "XF86MonBrightnessDown".action.spawn = [
      "noctalia"
      "msg"
      "brightness-down"
    ];
    "Mod+Shift+S".action.screenshot = [ ];
  };

  programs.noctalia.settings = {
    bar.main.end = lib.mkForce [
      "tray"
      "notifications"
      "clipboard"
      "network"
      "bluetooth"
      "volume"
      "brightness"
      "battery"
      "control-center"
      "session"
    ];

    # Runs after the shared lock (600 s) and screen-off (660 s); never suspends on AC
    idle.behavior.suspend-on-battery = {
      action = "command";
      command = "${pkgs.systemd}/bin/systemd-ac-power || ${pkgs.systemd}/bin/systemctl suspend";
      timeout = 900;
      enabled = true;
    };
  };

  sshClients.enableAll = true;
}
