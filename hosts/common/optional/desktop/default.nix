# System-level desktop environment entry point.
# Shared infrastructure: display manager, polkit, keyring, portals, fonts.
# Desktop-specific configs (niri, gnome) are in their own files.
{ pkgs, ... }:
{
  imports = [
    ./niri.nix
    ./gnome.nix
    ./i18n.nix
    ./keyd.nix
  ];

  hostSpec.useYubikey = true;

  # GDM lists both sessions; niri is preselected, GNOME stays as the fallback.
  services.displayManager.defaultSession = "niri";

  # ── Shared Security & Credential Services ─────────────
  # Polkit agents: GNOME has its own, niri gets one from niri-flake.
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;
  services.gnome.gcr-ssh-agent.enable = false;

  # ── XDG Portals (shared base) ─────────────────────────
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-gnome
    ];
  };

  # Electron/Chromium native Wayland
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # ── System Fonts ──────────────────────────────────────
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
    noto-fonts-color-emoji
    nerd-fonts.jetbrains-mono
  ];

  environment.systemPackages = with pkgs; [
    ghostty
    wl-clipboard
  ];
}
