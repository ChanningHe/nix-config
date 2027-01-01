# Per-user yubikey-agent on a fixed socket, run by launchd.
#
# - Serves only the PIV keys of the plugged-in YubiKey and refuses ssh-add, so
#   software keys are used straight from their files.
# - SSH_AUTH_SOCK / SSH_ASKPASS exported to shells and to GUI apps (launchctl setenv).
# - Built-in askpass: dialogs only, for prompts of ssh itself. The agent has its own PIN dialog.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.sshAgent;

  askpass = pkgs.writeScript "ssh-askpass" ''
    #!/usr/bin/osascript
    on run argv
      set msg to item 1 of argv
      set promptKind to system attribute "SSH_ASKPASS_PROMPT"
      activate
      if promptKind is "none" then
        display dialog msg with title "SSH" buttons {"OK"} default button "OK" with icon caution giving up after 60
        return
      end if
      if promptKind is "confirm" then
        display dialog msg buttons {"No", "Yes"} default button "Yes" cancel button "No"
        return
      end if
      if msg ends with ":" or msg ends with ": " then
        return text returned of (display dialog msg default answer "" with hidden answer)
      end if
      display dialog msg buttons {"No", "Yes"} default button "No" cancel button "No"
      return "yes"
    end run
  '';

  agentEnv = {
    SSH_AUTH_SOCK = cfg.socket;
    SSH_ASKPASS = "${askpass}";
    DISPLAY = ":0";
  };

  # launchd.user.envVariables only runs at switch time; this re-applies at every login.
  setGuiEnv = pkgs.writeShellScript "ssh-agent-setenv" (
    lib.concatStrings (
      lib.mapAttrsToList (k: v: "/bin/launchctl setenv ${k} ${lib.escapeShellArg v}\n") agentEnv
    )
  );
in
{
  options.sshAgent = {
    enable = lib.mkEnableOption "launchd-managed yubikey-agent on a fixed socket";
    socket = lib.mkOption {
      type = lib.types.str;
      default = "/Users/${config.hostSpec.username}/.ssh/ssh-agent.sock";
      description = "Absolute path of the agent socket.";
    };
  };

  config = lib.mkIf cfg.enable {
    launchd.user.agents.ssh-agent.serviceConfig = {
      ProgramArguments = [
        (lib.getExe pkgs.unstable.yubikey-agent)
        "-l"
        cfg.socket
      ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardErrorPath = "/Users/${config.hostSpec.username}/Library/Logs/yubikey-agent.log";
    };

    launchd.user.agents.ssh-agent-env.serviceConfig = {
      ProgramArguments = [ "${setGuiEnv}" ];
      RunAtLoad = true;
    };

    environment.variables = agentEnv;
  };
}
