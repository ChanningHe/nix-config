# Noctalia: desktop shell providing bar, launcher, notifications, lock screen, wallpaper, idle.
# Only values that differ from the v5 defaults are set; the rest stays editable in its settings UI.
{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  # niri has no startup feedback, so the launcher panel closes and nothing shows until the window
  # maps. This shows a notification until a window opens or gets focus, and puts the app in its
  # own scope: children of noctalia.service die whenever a config change restarts the shell.
  appLaunch = pkgs.writeShellApplication {
    name = "noctalia-app-launch";
    runtimeInputs = with pkgs; [
      coreutils
      glib
      jq
      libnotify
    ];
    text = ''
      name=''${1##*/}
      name=''${name#.}
      name=''${name%-wrapped}

      # Feedback is best-effort; nothing here may keep the app from starting.
      before=$(niri msg -j windows | jq -c 'map(.id)') || before='[]'
      focused=$(niri msg -j focused-window | jq '.id // null') || focused=null
      note=$(notify-send --print-id --app-name=Launcher --icon="$name" --expire-time=15000 "正在启动 $name…") || note=

      [ -n "$note" ] && (
        timeout 15 niri msg -j event-stream \
          | jq --unbuffered --argjson before "$before" --argjson focused "$focused" '
              def new: select(. != null and (IN($before[]) | not));
              (.WindowsChanged.windows[]?.id | new),
              (.WindowOpenedOrChanged.window.id | new),
              (.WindowFocusChanged.id | select(. != null and . != $focused))' \
          | {
            # Close inside the pipeline: the pipeline itself only ends at the next event or timeout.
            read -r _ || true
            gdbus call --session --dest org.freedesktop.Notifications \
              --object-path /org/freedesktop/Notifications \
              --method org.freedesktop.Notifications.CloseNotification "$note" >/dev/null || true
          }
      ) &

      exec systemd-run --user --scope --quiet --collect -- "$@"
    '';
  };
in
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
          "brightness"
          "volume"
          "control-center"
          "session"
        ];
      };

      shell.launch_apps_custom_command = "${lib.getExe appLaunch} $CMD";

      # The display hangs off the NVIDIA card with no kernel backlight, so DDC/CI is the only path.
      brightness.enable_ddcutil = true;

      theme.templates.builtin_ids = [ "niri" ];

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
