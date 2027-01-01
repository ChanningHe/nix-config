# Core functionality for every nix-darwin host
# NOTE(starter): Declare any darwin-specific, core configurations here.
{
  inputs,
  config,
  lib,
  ...
}:
{
  # Set the host platform for Darwin
  nixpkgs.hostPlatform = lib.mkDefault "aarch64-darwin";
  # Darwin-specific system settings
  system.configurationRevision = null;
  # Set primary user for user-level launchd agents
  system.primaryUser = config.hostSpec.username;
  # sudo via YubiKey/Touch ID: see services/yubikey.nix

  #
  # ========== Nix Helper ==========
  #
  programs.nh = {
    enable = true;
    clean.enable = true;
    clean.extraArgs = "--keep-since 20d --keep 20";
  };

  #
  # ========== Darwin settings ==========
  #
  # Reference: https://nix-darwin.github.io/nix-darwin/manual/index.html
  system.defaults = {
    # false means “One at a time” true means “All at once”
    WindowManager.AppWindowGroupingBehavior = false;

    NSGlobalDomain = {
      #Sets the speed of window resizing
      NSWindowResizeTime = 0.5;
    };
    finder = {
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      CreateDesktop = true;
      FXEnableExtensionChangeWarning = false;
      ShowPathbar = true;
      ShowStatusBar = true;
      _FXShowPosixPathInTitle = true;
    };
    dock = {
      autohide = false;
      show-recents = false;
      expose-animation-duration = 0.2;
      autohide-time-modifier = 0.2;
      tilesize = 50;
      magnification = false;
      largesize = 64;
      orientation = "bottom";
      mineffect = "scale";
      launchanim = false;
    };
    ".GlobalPreferences"."com.apple.mouse.scaling" = -1.0;
  };

  #
  # ========== SSH client ==========
  #
  # Apple's crypto.conf (via 100-macos.conf) prefers P-256 key exchange. ssh
  # keeps the first value it reads, so this file has to sort before that one.
  environment.etc."ssh/ssh_config.d/000-pq-kex.conf".text = ''
    KexAlgorithms ^mlkem768x25519-sha256
  '';

  # ========== Nix Registry & NixPath ==========
  #
  # NOTE: On Darwin, we need to use mkForce to override nix-darwin's defaults
  nix = {
    # This will add each flake input as a registry
    # To make nix3 commands consistent with your flake
    registry = lib.mkForce (lib.mapAttrs (_: value: { flake = value; }) inputs);

    # This will add your inputs to the system's legacy channels
    # Making legacy nix commands consistent as well, awesome!
    nixPath = lib.mkForce (
      lib.mapAttrsToList (key: value: "${key}=${value.to.path}") config.nix.registry
    );
    # Enable linux-builder for Darwin
    #settings.linux-builder.enable = true;
    # disable case-sensitive path hack
    settings.use-case-hack = false;
    # Sandbox builds (nix-darwin defaults to off); "relaxed" lets the odd
    # __noChroot derivation opt out instead of failing.
    settings.sandbox = "relaxed";
  };
}
