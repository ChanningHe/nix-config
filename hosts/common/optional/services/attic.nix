{
  config,
  lib,
  pkgs,
  isDarwin, # Use isDarwin from specialArgs to avoid infinite recursion with config.hostSpec.isDarwin
  ...
}:
let
  hostName = config.hostSpec.hostName;
  # Per-host config takes precedence; fall back to global serviceInfo.attic
  atticInfo =
    config.hostSpec.serviceInfo.${hostName}.attic or config.hostSpec.serviceInfo.attic or { };
  servername = atticInfo.servername or "";
  endpoint = atticInfo.endpoint or "";

  # Extract hostname from endpoint (e.g., "attic.hlpj.cc/homielab" -> "attic.hlpj.cc")
  endpointHost = lib.head (lib.splitString "/" endpoint);

  # Cache name is the trailing path component of the endpoint
  cacheName = atticInfo.cache or (lib.last (lib.splitString "/" endpoint));

  userGroup = if isDarwin then "staff" else config.users.users.${config.hostSpec.username}.group;

  netrcPath = "${config.hostSpec.home}/.config/attic/netrc";
  configDir = "${config.hostSpec.home}/.config/attic";

  sopsFolder = config.hostSpec.sopsDir;
  hasSharedYaml = builtins.pathExists "${sopsFolder}/shared.yaml";
in
{
  config = lib.mkIf (servername != "" && endpoint != "") (
    {
      sops.secrets = lib.mkIf hasSharedYaml {
        "attic/token" = {
          sopsFile = "${sopsFolder}/shared.yaml";
          mode = "0400";
          owner = config.hostSpec.username;
          group = userGroup;
        };
      };

      sops.templates."attic-config.toml" = {
        content = ''
          default-server = "${servername}"

          [servers.${servername}]
          endpoint = "https://${endpoint}"
          token = "${config.sops.placeholder."attic/token"}"
        '';
        owner = config.hostSpec.username;
        group = userGroup;
        # Holds the push token; only the owner (CLI + attic-watch-store) reads it
        mode = "0600";
      };

      sops.templates."attic-netrc" = {
        content = ''
          machine ${endpointHost}
          password ${config.sops.placeholder."attic/token"}
        '';
        owner = config.hostSpec.username;
        group = userGroup;
        mode = "0600";
      };

      environment.systemPackages = [ pkgs.unstable.attic-client ];

      nix.settings = {
        # The cache advertises priority 41, behind cache.nixos.org (40); list
        # order only breaks ties, so override it to be asked first.
        substituters = lib.mkBefore [ "https://${endpoint}?priority=30" ];
        # Attic signs with the cache name, not the endpoint host.
        trusted-public-keys = lib.mkBefore [
          "${cacheName}:m9rTuwjBlORefVuHByPil1ymtrcqtJIQPh9AmXv93cU="
        ];
        netrc-file = netrcPath;
      };
    }
    # lib.optionalAttrs ensures the key is absent entirely on the other platform,
    # preventing "option does not exist" errors (lib.mkIf leaves the key present).
    // lib.optionalAttrs isDarwin {
      system.activationScripts.postActivation.text = ''
        mkdir -p ${configDir}
        chown ${config.hostSpec.username}:staff ${configDir}
        ln -sf ${config.sops.templates."attic-config.toml".path} ${configDir}/config.toml
        ln -sf ${config.sops.templates."attic-netrc".path} ${netrcPath}
      '';
    }
    // lib.optionalAttrs (!isDarwin) {
      # Auto-push every new store path to the cache, including ones substituted
      # from cache.nixos.org (attic skips those by default), so other hosts get
      # them from the LAN. Low-memory hosts stay a pull-only client.
      systemd.services.attic-watch-store = lib.mkIf (!config.hostSpec.isLowMem) {
        description = "Push new store paths to Attic cache ${cacheName}";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        # attic resolves config.toml/netrc relative to $HOME
        environment = {
          HOME = config.hostSpec.home;
          # tokio defaults to one worker per core; an idle watcher needs few.
          TOKIO_WORKER_THREADS = "4";
        };
        serviceConfig = {
          # watch-store exits if the server is down at startup, and the server
          # may be a container that comes up well after docker.service. Wait in
          # ExecStart, not ExecStartPre, so switch-to-configuration never blocks.
          ExecStart = pkgs.writeShellScript "attic-watch-store" ''
            until ${lib.getExe pkgs.curl} -fsS -o /dev/null --max-time 5 \
              --netrc-file ${netrcPath} https://${endpoint}/nix-cache-info; do
              echo "waiting for attic at ${endpoint}"
              sleep 5
            done
            exec ${pkgs.unstable.attic-client}/bin/attic watch-store \
              --ignore-upstream-cache-filter ${cacheName}
          '';
          User = config.hostSpec.username;
          Restart = "on-failure";
          RestartSec = 30;
        };
      };

      systemd.tmpfiles.rules = [
        "d ${config.hostSpec.home}/.config 0755 ${config.hostSpec.username} ${userGroup} -"
        "d ${configDir} 0755 ${config.hostSpec.username} ${userGroup} -"
        "L+ ${configDir}/config.toml - ${config.hostSpec.username} ${userGroup} - ${
          config.sops.templates."attic-config.toml".path
        }"
        "L+ ${netrcPath} - ${config.hostSpec.username} ${userGroup} - ${
          config.sops.templates."attic-netrc".path
        }"
      ];
    }
  );
}
