{
  config,
  inputs,
  pkgs,
  ...
}:
let
  hostName = config.hostSpec.hostName;
  deployKey = "nixbot/secrets-deploy-key";
  evalCacheDir = "/var/lib/nixbot/eval-cache";
  url = "https://github.com/ChanningHe/nix-config.git";

  # nixbot runs ssh in BatchMode with a throwaway HOME, so the host key must be pinned
  githubKnownHosts = pkgs.writeText "github-known-hosts" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
  '';
in
{
  imports = [ inputs.nixbot.nixosModules.nixbot ];

  # Read-only deploy key of nix-secrets; root-owned, handed over via LoadCredential
  sops.secrets.${deployKey}.sopsFile = "${config.hostSpec.sopsDir}/${hostName}.yaml";

  # nixbot is tested against the nixpkgs default; an old stateVersion would pick 16
  services.postgresql.package = pkgs.postgresql_18;

  services.nixbot = {
    enable = true;
    domain = config.hostSpec.networkInfo.hosts.${hostName}.ip4;
    nginx.enable = false;
    # Pull mode has no forge login, so nobody could restart or cancel a build otherwise
    allowUnauthenticatedControl = true;
    # Unset: nixbot sizes eval workers from free memory and cores on each run
    # evalWorkerCount = 2;
    # Per-worker ceiling in MiB
    evalMaxMemorySize = 8192;
    # Only our own branches are evaluated, so a writable cache shared across evals is safe
    evalCommand = [
      "${pkgs.unstable.iets}/bin/iets"
      "eval-jobs"
      "--cache-dir"
      evalCacheDir
    ];
    evalWritablePaths = [ evalCacheDir ];

    pullBased = {
      # Also authenticates the git+ssh nix-secrets input during flake prefetch
      sshPrivateKeyFile = config.sops.secrets.${deployKey}.path;
      sshKnownHostsFile = "${githubKnownHosts}";
      repositories = {
        nix-config = {
          inherit url;
          defaultBranch = "master";
        };
        # Pull mode polls one branch per project; this one builds the lock bumps
        # pushed by .github/workflows/flake-update.yml before they reach master
        nix-config-update = {
          inherit url;
          defaultBranch = "flake-update";
        };
      };
    };
  };

  # bwrap binds evalWritablePaths, so the directory must exist before the first eval
  systemd.tmpfiles.rules = [ "d ${evalCacheDir} 0700 nixbot nixbot - -" ];
}
