# The dotfiles stay a writable git checkout that dotfiles.toml links into
# $HOME, so they can be edited in place and used on machines without Nix.
# All sync policy lives in dotfiles-sync.sh: clone when missing, fast-forward
# only, never touch local edits, and leave a notice when a human must act.
#
# Activation runs the sync wherever activation has network and runs on every
# switch (Darwin, standalone). On NixOS activation runs early in boot without
# network and only when the home generation changes, so the NixOS module
# turns it off here and runs syncCommand from a system unit instead.
#
# The sync's output goes nowhere a user looks on NixOS, so interactive shells
# print the notice once. In zsh that happens before the p10k instant prompt,
# which must not be followed by console output.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles;

  sync = pkgs.writeShellApplication {
    name = "dotfiles-sync";
    runtimeInputs = [
      pkgs.bash
      pkgs.coreutils
      (if config.programs.git.enable then config.programs.git.package else pkgs.git)
    ];
    text = builtins.readFile ./dotfiles-sync.sh;
  };

  notice = builtins.readFile ./dotfiles-notice.sh;
in
{
  options.dotfiles = {
    enable = lib.mkEnableOption "the dotfiles checkout and its links";

    repoUrl = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/ChanningHe/dotfiles.git";
      description = ''
        Git URL the checkout is cloned from. It ends up in the Nix store, in
        systemd unit files and in the journal, so it must never carry
        credentials. HTTPS lets fresh hosts without SSH keys clone a public
        repo.
      '';
    };

    directory = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.config/dotfiles";
      defaultText = lib.literalExpression ''"''${config.home.homeDirectory}/.config/dotfiles"'';
      description = "Writable checkout the links point into.";
    };

    syncOnActivation = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether home-manager activation runs the sync.";
    };

    syncCommand = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${lib.getExe sync} ${lib.escapeShellArg cfg.directory} ${lib.escapeShellArg cfg.repoUrl}";
      defaultText = lib.literalMD "the packaged `dotfiles-sync DIR URL`";
      description = "Sync command without its ATTEMPTS argument.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.directory != "" && cfg.directory != "/";
        message = "dotfiles.directory must be a non-root path";
      }
      {
        assertion = cfg.directory != config.home.homeDirectory;
        message = "dotfiles.directory must not be the home directory itself";
      }
    ];

    home.activation.dotfiles = lib.mkIf cfg.syncOnActivation (
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${cfg.syncCommand} 1 || true
      ''
    );

    programs.bash.initExtra = notice;
    programs.zsh.initContent = lib.mkOrder 450 notice;
  };
}
