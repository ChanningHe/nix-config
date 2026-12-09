# Noctalia: desktop shell providing bar, launcher, notifications, lock screen, wallpaper, idle.
# Only values that differ from the v5 defaults are set; the rest stays editable in its settings UI.
{ inputs, lib, ... }:
{
  imports = [
    inputs.noctalia.homeModules.default
  ];

  programs.noctalia = {
    enable = true;
    systemd.enable = true;

    settings = {
      bar.main = {
        position = "top";
        background_opacity = 0.9;
        start = [
          "launcher"
          "clock"
          "active_window"
          "media"
        ];
        center = [ "workspaces" ];
        end = [
          "tray"
          "notifications"
          "clipboard"
          "volume"
          "control-center"
          "session"
        ];
      };

      backdrop = {
        enabled = true;
        blur_intensity = 0.4;
        tint_intensity = 0.6;
      };

      # Lock and blank only: this machine has to stay reachable, so no idle suspend.
      idle.behavior = {
        lock = {
          action = "lock";
          timeout = 600;
          enabled = true;
        };
        screen-off = {
          action = "screen_off";
          timeout = 660;
          enabled = true;
        };
      };
    };
  };

  # The module binds the unit to graphical-session.target, which GNOME reaches too.
  systemd.user.services.noctalia = {
    Unit.After = lib.mkForce [ "niri.service" ];
    Unit.PartOf = lib.mkForce [ "niri.service" ];
    Install.WantedBy = lib.mkForce [ "niri.service" ];
  };
}
