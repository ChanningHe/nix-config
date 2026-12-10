# A failed unit makes switch-to-configuration exit 4 and deploy-rs roll back,
# so the unit must never end up failed: "-" ignores the sync's exit code and
# there is no RuntimeMaxSec (the sync bounds its own network calls). Type=exec
# keeps boot and switch from waiting on the network. switch re-starts the
# active multi-user.target, which starts this unit again; restartIfChanged is
# off so a switch never kills a clone or merge in progress.
{
  config,
  lib,
  utils,
  ...
}:
let
  users = lib.filterAttrs (_: hm: hm.dotfiles.enable) config.home-manager.users;
in
{
  home-manager.sharedModules = [
    ../../home/dotfiles.nix
    { dotfiles.syncOnActivation = false; }
  ];

  systemd.services = lib.mapAttrs' (
    _: hm:
    let
      user = hm.home.username;
      # `after` must name home-manager's unit exactly, and home-manager escapes it.
      unitUser = utils.escapeSystemdPath user;
    in
    lib.nameValuePair "dotfiles-sync-${unitUser}" {
      description = "Sync dotfiles for ${user}";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "home-manager-${unitUser}.service"
      ];
      restartIfChanged = false;
      serviceConfig = {
        Type = "exec";
        User = user;
        ExecStart = "-${hm.dotfiles.syncCommand} 20";
      };
    }
  ) users;
}
