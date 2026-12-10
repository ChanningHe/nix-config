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

  # Laid out as in the repo: the bats file finds the scripts relative to itself.
  batsTree = pkgs.lib.fileset.toSource {
    root = ../.;
    fileset = pkgs.lib.fileset.unions [
      ./dotfiles-sync.bats
      ../modules/home/dotfiles-sync.sh
      ../modules/home/dotfiles-notice.sh
    ];
  };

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
    users.users.tester.isNormalUser = true;
    environment.systemPackages = [
      pkgs.bats
      pkgs.git
    ];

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


      def as_alice(cmd):
          return machine.succeed(f"su -l alice -c '{cmd}'").strip()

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

      with subtest("new upstream commit is fast-forwarded on switch"):
          machine.wait_until_fails("systemctl is-active dotfiles-sync-alice.service", timeout=dt.timedelta(minutes=1))
          as_alice("git clone -q /srv/alice.git /tmp/work")
          as_alice("echo new >/tmp/work/new.conf && git -C /tmp/work add new.conf")
          as_alice("git -C /tmp/work -c user.name=t -c user.email=t@t commit -qm new")
          new = as_alice("git -C /tmp/work rev-parse HEAD")
          as_alice("git -C /tmp/work push -q origin main")
          assert as_alice("git -C /srv/alice.git rev-parse main") == new
          machine.succeed("/run/current-system/bin/switch-to-configuration test")
          machine.wait_until_succeeds(
              f"test \"$(su -l alice -c 'git -C .config/dotfiles rev-parse HEAD')\" = {new}",
              timeout=dt.timedelta(minutes=1),
          )
          machine.wait_until_fails("systemctl is-active dotfiles-sync-alice.service", timeout=dt.timedelta(minutes=1))
          machine.fail("test -e /home/alice/.local/state/dotfiles/notice")

      with subtest("bats suite passes on NixOS"):
          out = machine.succeed("su -l tester -c 'bats --formatter tap ${batsTree}/tests/dotfiles-sync.bats' 2>&1")
          print(out)

      with subtest("home-manager activation does not sync on NixOS"):
          machine.fail("grep -rF '${alice.dotfiles.syncCommand}' ${alice.home.activationPackage}/")
    '';
}
