{ pkgs, home-manager }:
let
  upstream = pkgs.runCommand "dotfiles-upstream" { nativeBuildInputs = [ pkgs.git ]; } ''
    export HOME=$TMPDIR GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
    git init -q -b main work
    echo 'echo run >>"$HOME/getdots.runs"' >work/getdots.sh
    git -C work add getdots.sh
    git -C work commit -qm init
    git clone -q --bare work $out
  '';

  hmUser = repoUrl: {
    home.stateVersion = "25.11";
    dotfiles = {
      enable = true;
      inherit repoUrl;
    };
  };
in
pkgs.testers.runNixOSTest {
  name = "dotfiles-sync";

  nodes.machine = {
    imports = [
      home-manager.nixosModules.home-manager
      ../modules/hosts/nixos/dotfiles.nix
    ];

    system.switch.enable = true;
    users.users.alice.isNormalUser = true;
    users.users.bob.isNormalUser = true;

    home-manager.useGlobalPkgs = true;
    home-manager.users.alice = hmUser "file:///srv/alice.git";
    home-manager.users.bob = hmUser "file:///srv/never.git";

    # alice's 20 attempts must outlast the 30 s before her upstream appears;
    # bob's should run out quickly.
    systemd.services.dotfiles-sync-alice.environment.DOTFILES_RETRY_SLEEP = "5";
    systemd.services.dotfiles-sync-bob.environment.DOTFILES_RETRY_SLEEP = "1";
  };

  testScript =
    { nodes, ... }:
    let
      alice = nodes.machine.home-manager.users.alice;
    in
    ''
      import datetime as dt

      runs = "wc -l </home/alice/getdots.runs"

      machine.wait_for_unit("multi-user.target")

      with subtest("upstream that appears 30 s after boot is cloned by retrying"):
          machine.sleep(duration=dt.timedelta(seconds=30))
          machine.succeed(
              "mkdir -p /srv",
              "cp -r ${upstream} /srv/alice.git",
              "chmod -R u+w /srv/alice.git",
              "chown -R alice /srv/alice.git",
          )
          machine.wait_until_succeeds("test -s /home/alice/getdots.runs", timeout=dt.timedelta(minutes=2))
          machine.succeed("test -d /home/alice/.config/dotfiles/.git")
          machine.succeed("journalctl -b -u dotfiles-sync-alice.service | grep -F 'clone attempt 1/20 failed'")

      with subtest("unreachable upstream leaves a notice, not a failed unit"):
          machine.wait_until_succeeds("test -e /home/bob/.local/state/dotfiles/notice", timeout=dt.timedelta(minutes=2))
          machine.wait_until_fails("systemctl is-active dotfiles-sync-bob.service", timeout=dt.timedelta(seconds=30))
          machine.fail("systemctl is-failed dotfiles-sync-bob.service")
          machine.succeed("head -n 1 /home/bob/.local/state/dotfiles/notice | grep '^dotfiles: not cloned'")

      with subtest("switch succeeds and runs the sync again"):
          machine.wait_until_fails("systemctl is-active dotfiles-sync-alice.service", timeout=dt.timedelta(seconds=30))
          before = int(machine.succeed(runs))
          machine.succeed("/run/current-system/bin/switch-to-configuration test")
          machine.wait_until_succeeds(f"test $({runs}) -gt {before}", timeout=dt.timedelta(minutes=1))
          machine.fail("systemctl is-failed dotfiles-sync-bob.service")

      with subtest("home-manager activation does not sync on NixOS"):
          machine.fail("grep -rF '${alice.dotfiles.syncCommand}' ${alice.home.activationPackage}/")
    '';
}
