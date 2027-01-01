#
# This file defines overlays/custom modifications to upstream packages
#

{ inputs, lib, ... }:

let
  # Add in custom packages from this config. Directory layout and dispatch
  # rules (common, per-platform, per-arch) live in lib/scan-packages.nix so the
  # `packages` flake output and this overlay agree on what's exposed where.
  additions =
    final: prev:
    lib.custom.scanPackages {
      pkgs = final;
      # Read platform from prev to avoid fixpoint recursion on final.stdenv.
      hostPlatform = prev.stdenv.hostPlatform;
      root = ../pkgs;
    };

  # Linux-only package overrides (EmergentMind/nix-config pattern). Uncomment an entry
  # to pull that package from the unstable channel on Linux.
  linuxModifications =
    final: prev:
    prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
      # neovim = final.unstable.neovim;
      # neovide = final.unstable.neovide;
      # vimPlugins = final.unstable.vimPlugins;

      # First release that verifies ssh-mldsa44-ed25519 keys; nixpkgs has 1.2.1.
      pam_rssh = prev.pam_rssh.overrideAttrs (
        finalAttrs: old: {
          version = "1.2.4-rc1";
          src = prev.fetchFromGitHub {
            owner = "z4yx";
            repo = "pam_rssh";
            tag = "v${finalAttrs.version}";
            hash = "sha256-+RIAryn073zG8fCZvBH96Lk5JqnPkIPpuu+J48bF7/k=";
            fetchSubmodules = true;
          };
          cargoDeps = prev.rustPlatform.fetchCargoVendor {
            inherit (finalAttrs) src;
            hash = "sha256-5oIokagRUQaiXZ/EBVyiw1Dpb8EEf9nanKJWNoI2iS0=";
          };
          nativeBuildInputs = old.nativeBuildInputs ++ [ prev.rustPlatform.bindgenHook ];
        }
      );
    };

  modifications = final: prev: {
    # example = prev.example.overrideAttrs (oldAttrs: let ... in {
    # ...
    # });
  };

  unstable-packages = final: _prev: {
    unstable = import inputs.nixpkgs-unstable {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
      overlays = [
        (_: uprev: {
          # Upstream streams each NAR through an unbounded channel, so a slow
          # upload buffers the whole NAR in RAM (15.8G peak in watch-store).
          attic-client = uprev.attic-client.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./attic-bounded-nar-channel.patch ];
          });
        })
      ];
    };
  };

in
{
  default =
    final: prev:

    (additions final prev)
    // (modifications final prev)
    // (linuxModifications final prev)
    // (unstable-packages final prev);
}
