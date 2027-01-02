# Shell for bootstrapping flake-enabled nix and other tooling
{
  pkgs ?
    # If pkgs is not defined, instantiate nixpkgs from locked commit
    let
      lock = (builtins.fromJSON (builtins.readFile ./flake.lock)).nodes.nixpkgs.locked;
      nixpkgs = fetchTarball {
        url = "https://github.com/nixos/nixpkgs/archive/${lock.rev}.tar.gz";
        sha256 = lock.narHash;
      };
    in
    import nixpkgs { overlays = [ ]; },
  checks,
  ...
}:
{
  # mkShellNoCC: nothing here compiles, and mkShell's stdenv drags in
  # clang/llvm/apple-sdk (~1.1 GiB on darwin) for no reason.
  default = pkgs.mkShellNoCC {
    NIX_CONFIG = "extra-experimental-features = nix-command flakes";
    BOOTSTRAP_USER = "channinghe";
    BOOTSTRAP_SSH_PORT = "22";
    # sops asks for identities on every decryption, so it uses whichever YubiKey is plugged in
    SOPS_AGE_KEY_CMD = "age-plugin-yubikey --identity";

    nativeBuildInputs = builtins.attrValues {
      inherit (pkgs)
        # mkShell puts the minimal stdenv bash (no readline) on PATH, which
        # shadows the system bashInteractive and breaks flyline; re-shadow it
        bashInteractive
        nix
        home-manager
        nh
        # Full git pulls python3 -> apple-sdk -> llvm (~1.3 GiB on darwin).
        # Minimal lacks osxkeychain/send-email/manpages; remotes are ssh.
        gitMinimal
        just
        sops
        jq # used by spawn.sh
        yq-go # yq for yaml, used by helpers.sh (sops_update_age_key, creation rules)
        age # for bootstrap script
        age-plugin-yubikey
        ;
    };

    # Thin pre-commit hook. Delegates the actual run to the `.#pre-commit`
    # devShell so shellcheck / nixfmt / deadnix / pre-commit-hooks are only
    # realized on the first `git commit`. `--profile` registers the whole
    # pre-commit env (pre-commit itself + hook tools) as a GC root, so a
    # `nix-collect-garbage` doesn't force a re-download on the next commit.
    # The shell may be entered from another repo, whose hooks are not ours.
    shellHook = ''
      if [ -d .git ] && cmp -s shell.nix ${./shell.nix}; then
        cat > .git/hooks/pre-commit <<'HOOK'
      #!/bin/sh
      set -e
      cd "$(git rev-parse --show-toplevel)"
      mkdir -p .direnv
      exec nix --extra-experimental-features "nix-command flakes" \
        develop --profile .direnv/pre-commit-profile .#pre-commit --command \
        pre-commit run --hook-stage pre-commit --color always "$@"
      HOOK
        chmod +x .git/hooks/pre-commit
      fi
    '';
  };

  # Heavy pre-commit environment. Entered lazily by the thin git hook above,
  # or explicitly with `nix develop .#pre-commit` / `just check`.
  pre-commit = pkgs.mkShellNoCC {
    buildInputs = checks.pre-commit-check.enabledPackages ++ [ pkgs.pre-commit ];

    # Materialize the config JSON (same one git-hooks.nix would produce) at
    # the path pre-commit reads it from, as an indirect GC root.
    shellHook = ''
      nix-store --add-root .pre-commit-config.yaml --indirect --realise \
        ${checks.pre-commit-check.config.configFile} >/dev/null
    '';
  };
}
