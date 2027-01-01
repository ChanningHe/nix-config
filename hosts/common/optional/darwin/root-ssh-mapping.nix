# SSH config for the nix-daemon (root) to reach remote builders. IdentitiesOnly
# limits it to the builder's own sshKey, so builds never trigger a YubiKey touch.
{
  config,
  lib,
  ...
}:
let
  primaryUser = config.hostSpec.username;
  primaryUserHome = "/Users/${primaryUser}";

  sshClientsInfo = config.hostSpec.sshClientsInfo;

  # Render one root-scoped block per host so root can resolve builder aliases.
  # `localuser` (not `user`) matches the local nix-daemon, not the remote login.
  formatRootHostBlock =
    name: configStr:
    let
      lines = lib.filter (l: l != "") (lib.splitString "\n" (lib.trim configStr));
      indented = lib.concatStringsSep "\n" (map (l: "  ${lib.trim l}") lines);
    in
    "Match localuser root host ${name}\n${indented}";

  rootHostBlocks = lib.concatStringsSep "\n\n" (
    lib.mapAttrsToList formatRootHostBlock sshClientsInfo
  );
in
{
  environment.etc."ssh/ssh_config.d/999-root-builder.conf".text = ''
    Match localuser root
      UserKnownHostsFile ${primaryUserHome}/.ssh/known_hosts
      GlobalKnownHostsFile /etc/ssh/ssh_known_hosts
      StrictHostKeyChecking accept-new
      ControlMaster auto
      ControlPath ${primaryUserHome}/.ssh/sockets/root-S.%r@%h:%p
      ControlPersist 20m
      ServerAliveInterval 60
      ServerAliveCountMax 3
      IdentitiesOnly yes

    ${rootHostBlocks}
  '';
}
