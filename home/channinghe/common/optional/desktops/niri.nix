# User-level niri compositor settings: keybinds, layout, window rules, startup programs.
# NOTE: programs.niri.settings is available here because nixosModules.niri
# auto-imports homeModules.config for all home-manager users.
{
  inputs,
  lib,
  options,
  ...
}:
let
  noctalia =
    cmd:
    [
      "noctalia"
      "msg"
    ]
    ++ (lib.splitString " " cmd);
in
{
  programs.niri.settings = {
    prefer-no-csd = true;

    # ── Input ──────────────────────────────────────────────
    input = {
      keyboard.repeat-delay = 300;
      keyboard.repeat-rate = 40;
      mouse.accel-profile = "flat";
      focus-follows-mouse.enable = true;
    };

    hotkey-overlay.skip-at-startup = true;

    # ── Layout ─────────────────────────────────────────────
    layout = {
      gaps = 8;
      center-focused-column = "on-overflow";

      preset-column-widths = [
        { proportion = 1.0 / 3.0; }
        { proportion = 1.0 / 2.0; }
        { proportion = 2.0 / 3.0; }
      ];
      default-column-width = {
        proportion = 1.0 / 2.0;
      };

      focus-ring = {
        enable = true;
        width = 2;
      };
      border.enable = false;
      shadow.enable = true;
    };

    # ── Window Rules ──────────────────────────────────────
    window-rules = [
      # Rounded corners for all windows (matches Noctalia's aesthetic)
      {
        geometry-corner-radius =
          let
            r = 10.0;
          in
          {
            top-left = r;
            top-right = r;
            bottom-left = r;
            bottom-right = r;
          };
        clip-to-geometry = true;
      }
      {
        matches = [ { app-id = "dev.noctalia.Noctalia"; } ];
        open-floating = true;
        default-column-width.fixed = 1080;
        default-window-height.fixed = 920;
      }
    ];

    # ── Debug ─────────────────────────────────────────────
    # Required for Noctalia notification actions and window activation
    debug.honor-xdg-activation-with-invalid-serial = true;

    # ── Layer Rules ───────────────────────────────────────
    # Noctalia's blurred wallpaper copy behind the overview (needs [backdrop] enabled)
    layer-rules = [
      {
        matches = [
          { namespace = "^noctalia-backdrop"; }
        ];
        place-within-backdrop = true;
      }
    ];

    # ── Keybinds ──────────────────────────────────────────
    # All actions use explicit `.action.name = args;` attribute syntax.
    # No-arg actions pass `[]`, parameterized actions pass their value.
    binds = {
      # -- Window Management --
      "Mod+Q".action.close-window = [ ];
      "Mod+F".action.maximize-column = [ ];
      "Mod+Shift+F".action.fullscreen-window = [ ];
      "Mod+C".action.center-column = [ ];

      # Focus navigation (arrow keys)
      "Mod+Left".action.focus-column-left = [ ];
      "Mod+Right".action.focus-column-right = [ ];
      "Mod+Up".action.focus-window-or-workspace-up = [ ];
      "Mod+Down".action.focus-window-or-workspace-down = [ ];

      # Focus navigation (vim keys)
      "Mod+H".action.focus-column-left = [ ];
      "Mod+L".action.focus-column-right = [ ];
      "Mod+K".action.focus-window-or-workspace-up = [ ];
      "Mod+J".action.focus-window-or-workspace-down = [ ];

      # Move windows (arrow keys)
      "Mod+Shift+Left".action.move-column-left = [ ];
      "Mod+Shift+Right".action.move-column-right = [ ];
      "Mod+Shift+Up".action.move-window-up-or-to-workspace-up = [ ];
      "Mod+Shift+Down".action.move-window-down-or-to-workspace-down = [ ];

      # Move windows (vim keys)
      "Mod+Shift+H".action.move-column-left = [ ];
      "Mod+Shift+L".action.move-column-right = [ ];
      "Mod+Shift+K".action.move-window-up-or-to-workspace-up = [ ];
      "Mod+Shift+J".action.move-window-down-or-to-workspace-down = [ ];

      # Column width presets (1/3, 1/2, 2/3)
      "Mod+R".action.switch-preset-column-width = [ ];
      "Mod+Minus".action.set-column-width = "-10%";
      "Mod+Equal".action.set-column-width = "+10%";

      # Workspaces (by index)
      "Mod+1".action.focus-workspace = 1;
      "Mod+2".action.focus-workspace = 2;
      "Mod+3".action.focus-workspace = 3;
      "Mod+4".action.focus-workspace = 4;
      "Mod+5".action.focus-workspace = 5;
      "Mod+Shift+1".action.move-column-to-workspace = 1;
      "Mod+Shift+2".action.move-column-to-workspace = 2;
      "Mod+Shift+3".action.move-column-to-workspace = 3;
      "Mod+Shift+4".action.move-column-to-workspace = 4;
      "Mod+Shift+5".action.move-column-to-workspace = 5;

      # Consume / expel windows within columns
      "Mod+Comma".action.consume-window-into-column = [ ];
      "Mod+Period".action.expel-window-from-column = [ ];

      # Tabbed columns
      "Mod+W".action.toggle-column-tabbed-display = [ ];

      "Mod+Shift+Space".action.toggle-window-floating = [ ];
      "Mod+Shift+Slash".action.show-hotkey-overlay = [ ];

      # -- Screenshots --
      "Print".action.screenshot = [ ];
      "Mod+Print".action.screenshot-screen = { };
      "Mod+Shift+Print".action.screenshot-window = { };

      # -- Overview (like macOS Mission Control) --
      "Mod+Tab".action.toggle-overview = [ ];

      # -- Applications --
      "Mod+T".action.spawn = [ "ghostty" ];
      "Mod+Return".action.spawn = [ "ghostty" ];

      # -- Noctalia Shell Integration --
      "Mod+Space".action.spawn = noctalia "panel-toggle launcher";
      "Mod+Escape".action.spawn = noctalia "panel-toggle session";
      "Mod+S".action.spawn = noctalia "panel-toggle control-center";
      "Mod+V".action.spawn = noctalia "panel-toggle clipboard";
      "Mod+Alt+L".action.spawn = noctalia "session lock";

      # -- Media / Hardware Keys --
      "XF86AudioRaiseVolume".action.spawn = noctalia "volume-up";
      "XF86AudioLowerVolume".action.spawn = noctalia "volume-down";
      "XF86AudioMute".action.spawn = noctalia "volume-mute";
      "XF86AudioMicMute".action.spawn = noctalia "mic-mute";
      "XF86AudioPlay".action.spawn = noctalia "media toggle";
      "XF86AudioNext".action.spawn = noctalia "media next";
      "XF86AudioPrev".action.spawn = noctalia "media previous";

      # -- Session --
      "Mod+Shift+E".action.quit = [ ];
    };
  };

  # Noctalia's niri template writes theme colors to ~/.config/niri/noctalia.kdl and would append
  # the include itself, which fails on the read-only config. `optional` keeps the config valid
  # before the first theme render and inside the validation sandbox.
  programs.niri.config = options.programs.niri.config.default ++ [
    (inputs.niri.lib.kdl.leaf "include" [
      { optional = true; }
      "noctalia.kdl"
    ])
  ];
}
