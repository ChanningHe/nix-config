{
  description = "ChanningHe's Nix-Config Starter";
  outputs =
    {
      self,
      nixpkgs,
      nix-darwin,
      ...
    }@inputs:
    let
      inherit (self) outputs;

      #
      # ========= Architectures =========
      #
      # NOTE(starter): Comment or uncomment architectures below as required by your hosts.
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-darwin"
        "aarch64-linux"
      ];

      # ========== Extend lib with lib.custom ==========
      # Built per nixpkgs so Darwin hosts get the lib of the nixpkgs they evaluate against.
      mkLib = np: np.lib.extend (self: super: { custom = import ./lib { inherit (np) lib; }; });
      lib = mkLib nixpkgs;
      darwinLib = mkLib inputs.nixpkgs-darwin;

      # Hosts that evaluate against another nixpkgs than ours
      hostNixpkgs = {
        Werneri = inputs.aurora.inputs.nixpkgs;
      };

    in
    {
      #
      # ========= Overlays =========
      #
      # Custom modifications/overrides to upstream packages
      overlays = import ./overlays { inherit inputs lib; };

      #
      # ========= Host Configurations =========
      #
      # Building configurations is available through `just switch` or `nixos-rebuild --flake .#hostname`
      nixosConfigurations = builtins.listToAttrs (
        map (host: {
          name = host;
          value =
            let
              np = hostNixpkgs.${host} or nixpkgs;
            in
            np.lib.nixosSystem {
              specialArgs = {
                inherit inputs outputs;
                lib = mkLib np;
                isDarwin = false;
              };
              modules = [ ./hosts/nixos/${host} ];
            };
        }) (builtins.attrNames (builtins.readDir ./hosts/nixos))
      );

      darwinConfigurations = builtins.listToAttrs (
        map (host: {
          name = host;
          value = nix-darwin.lib.darwinSystem {
            specialArgs = {
              inherit inputs outputs;
              lib = darwinLib;
              isDarwin = true;
            };
            modules = [ ./hosts/darwin/${host} ];
          };
        }) (builtins.attrNames (builtins.readDir ./hosts/darwin))
      );

      #
      # ========= Standalone Home Manager =========
      #
      # Generic profiles to load home/<user> on any Linux host with nix.
      # Activate via `just home`. See homes.nix.
      homeConfigurations = import ./homes.nix { inherit inputs outputs lib; };

      #
      # ========= deploy-rs nodes =========
      #
      deploy = import ./deploy.nix {
        inherit inputs lib;
        nixosConfigurations = self.nixosConfigurations;
      };

      #
      # ========= CI jobs =========
      #
      # Built by nixbot (see nixbot.toml): the closure `just deploy <host>` activates.
      hydraJobs = lib.mapAttrs (_: node: node.profiles.system.path) self.deploy.nodes // {
        dotfiles-sync = import ./tests/dotfiles-vm.nix {
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          inherit (inputs) home-manager;
        };
      };

      #
      # ========= Packages =========
      #
      # Expose custom packages

      /*
        NOTE: This is only for exposing packages exterally; ie, `nix build .#packages.x86_64-linux.cd-gitroot`
        For internal use, these packages are added through the default overlay in `overlays/default.nix`
      */

      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ self.overlays.default ];
          };
        in
        lib.custom.scanPackages {
          inherit pkgs;
          root = ./pkgs;
        }
      );

      #
      # ========= Apps =========
      #
      apps = forAllSystems (system: {
        # `nix run .#deploy` — deploy-rs CLI pinned to the locked input, so it
        # matches the activation built by deploy.nix.
        deploy = {
          type = "app";
          program = "${inputs.deploy-rs.packages.${system}.default}/bin/deploy";
          meta.description = "deploy-rs CLI pinned to the locked input";
        };
        # `nix run .#home-manager` — home-manager CLI pinned to the locked
        # input, so standalone activation matches the homeConfigurations above.
        home-manager = {
          type = "app";
          program = "${inputs.home-manager.packages.${system}.default}/bin/home-manager";
          meta.description = "home-manager CLI pinned to the locked input";
        };
      });

      #
      # ========= Formatting =========
      #
      # Nix formatter available through 'nix fmt' https://github.com/NixOS/nixfmt
      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);
      # Pre-commit checks
      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        import ./checks.nix { inherit inputs system pkgs; }
      );

      #
      # ========= DevShell =========
      #
      # Custom shell for bootstrapping on new hosts, modifying nix-config, and secrets management
      devShells = forAllSystems (
        system:
        import ./shell.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          checks = self.checks.${system};
        }
      );
    };

  inputs = {
    #
    # ========= Official NixOS, Nix-Darwin, and HM Package Sources =========
    #
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    hardware = {
      url = "github:nixos/nixos-hardware";
      # Only used by its own tests/formatter; avoid a separate tarball nixpkgs
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Apple Silicon Linux. No follows: its binary cache only covers its own nixpkgs.
    aurora.url = "github:aurora-silicon/nixos-aurora/channel-testing";

    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.11";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      #url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };

    systems-linux.url = "github:nix-systems/default-linux";

    nix-vz-builder = {
      url = "github:ChanningHe/nix-vz-builder";
      # Upstream tracks nixpkgs-unstable; reuse ours instead of a 6th copy
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    #proxmox-nixos.url = "github:SaumonNet/proxmox-nixos";

    niri = {
      url = "github:sodiboo/niri-flake";
      # Only its NixOS/HM modules are used (package = pkgs.niri), so its own
      # nixpkgs copies (unstable + 25.11) would just sit in the lock unused.
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.nixpkgs-stable.follows = "nixpkgs";
    };

    noctalia = {
      url = "github:noctalia-dev/noctalia-shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Bash loadable builtin replacing readline: inline autosuggestions,
    # fuzzy tab completion, syntax highlighting, fuzzy Ctrl+R.
    flyline = {
      url = "github:HalFrgrd/flyline/v1.11.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nxv = {
    #   url = "github:utensils/nxv";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-facter-modules.url = "github:nix-community/nixos-facter-modules";

    deploy-rs = {
      url = "github:ChanningHe/deploy-rs/feat/host-status";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pre-commit-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      #inputs.nixpkgs.follows = "nixpkgs";
    };

    shunt = {
      url = "github:ChanningHe/shunt";
      # Only its HM module is used, which builds the package from our pkgs
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hermes-agent = {
      url = "github:NousResearch/hermes-agent";
      # nix/pm-packages.nix unconditionally patches patchelf with a 0.19.2-only
      # fix, but nixos-unstable reverted to 0.15.2, so the patch fails. Pin to
      # the rev upstream locks (patchelf 0.19.2); switch back to
      # `inputs.nixpkgs.follows = "nixpkgs-unstable"` once upstream gates it.
      inputs.nixpkgs.url = "github:NixOS/nixpkgs/02c087f3fe673c9e317f206a627cb6b910336dbe";
    };

    # S3-backed binary cache: CLI + post-build-hook auto-upload modules
    niks3 = {
      url = "github:Mic92/niks3";
      # Tracks a recent Go toolchain
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Nix CI service: evaluates and builds hydraJobs on every push
    nixbot = {
      url = "github:Mic92/nixbot";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Rex terminal multiplexer: prebuilt binary + NixOS server module
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Headless aarch64-darwin builder VM on ARM64 Linux (module builds from our pkgs)
    nix-orchard = {
      url = "github:ChanningHe/nix-orchard";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    #
    # ========= Personal Repositories =========
    #
    # Private secrets repo.
    # Authenticates via ssh and use shallow clone
    nix-secrets = {
      url = "git+ssh://git@github.com/ChanningHe/nix-secrets.git?ref=master&shallow=1";
      # `inputs = { }` does not drop its declared nixpkgs input; follow ours
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}
