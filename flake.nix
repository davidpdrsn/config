{
  description = "Personal multi-machine nix configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";

    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    # home-manager
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # declarative disk partitioning (used by nixos-anywhere installs)
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    # homebrew (macOS only)
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    homebrew-alexays = {
      url = "github:alexays/homebrew-tap";
      flake = false;
    };

    llm-agents.url = "github:numtide/llm-agents.nix";
    website.url = "git+ssh://git@github.com/davidpdrsn/website.git";
    "dnd-character-sheet".url = "git+ssh://git@github.com/davidpdrsn/dnd-character-sheet.git";
    "npc-browser" = {
      url = "github:davidpdrsn/npc-browser";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    tubecast = {
      url = "git+ssh://git@github.com/davidpdrsn/tubecast.git";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    ax = {
      url = "github:davidpdrsn/ax";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };

    # Other dev tools are managed via `just clone-dev-tools` + cargo install.
  };

  outputs = inputs @ {
    self,
    nix-darwin,
    nixpkgs,
    flake-utils,
    home-manager,
    nix-homebrew,
    homebrew-core,
    homebrew-cask,
    homebrew-alexays,
    ...
  }: let
    # Common arguments passed to all system and home-manager modules
    commonArgs = {
      inherit inputs self;
      username = "davidpdrsn";
    };

    # Build a home-manager config block with shared base + machine-specific overrides.
    # Usage: mkHomeManagerConfig [ ./nix/machines/<machine>/home.nix ]
    mkHomeManagerConfig = extraModules: {
      home-manager.useGlobalPkgs = true;
      home-manager.useUserPackages = true;
      home-manager.users.${commonArgs.username} = {
        imports = [./nix/home/home.nix] ++ extraModules;
      };
      home-manager.extraSpecialArgs = commonArgs;
    };
  in
    flake-utils.lib.eachSystem ["aarch64-darwin" "x86_64-linux"] (system: let
      pkgs = nixpkgs.legacyPackages.${system};
      llmAgentPackages = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      piWrapped = import ./nix/lib/pi-wrapped.nix {inherit pkgs inputs;};
    in
      {
        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            bun
            oxlint
            typescript-language-server
            just
            fzf
            git
            llmAgentPackages.codex
            piWrapped
            ripgrep
          ];
        };

        devShells.ci = pkgs.mkShell {
          packages = with pkgs; [
            bun
            oxlint
            just
          ];
        };
      }
      // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        apps.darwin-rebuild = {
          type = "app";
          program = "${nix-darwin.packages.${system}.darwin-rebuild}/bin/darwin-rebuild";
        };
      })
    // {
      # ── macOS (MacBook Pro) ──────────────────────────────────────────
      darwinConfigurations."macos" = nix-darwin.lib.darwinSystem {
        specialArgs = commonArgs;

        modules = [
          ./nix/machines/macbook-pro/configuration.nix

          {users.users.${commonArgs.username}.home = "/Users/${commonArgs.username}";}

          home-manager.darwinModules.home-manager
          (mkHomeManagerConfig [./nix/machines/macbook-pro/home.nix])

          nix-homebrew.darwinModules.nix-homebrew
          {
            nix-homebrew = {
              enable = true;
              enableRosetta = false;
              user = commonArgs.username;
              taps = {
                "homebrew/homebrew-core" = homebrew-core;
                "homebrew/homebrew-cask" = homebrew-cask;
                "alexays/homebrew-tap" = homebrew-alexays;
              };
              mutableTaps = false;
            };
          }
        ];
      };

      # ── NixOS (Hetzner VPS) ─────────────────────────────────────────
      nixosConfigurations."nix-4gb-nbg1-1" = nixpkgs.lib.nixosSystem {
        specialArgs = commonArgs;

        modules = [
          ./nix/machines/hetzner-1/configuration.nix

          home-manager.nixosModules.home-manager
          (mkHomeManagerConfig [./nix/machines/hetzner-1/home.nix])
        ];
      };

      nixosConfigurations."nix-4gb-nbg1-2" = nixpkgs.lib.nixosSystem {
        specialArgs = commonArgs;

        modules = [
          ./nix/machines/hetzner-2/configuration.nix

          home-manager.nixosModules.home-manager
          (mkHomeManagerConfig [./nix/machines/hetzner-2/home.nix])
        ];
      };

      # ── NixOS (AWS EC2 test box) ────────────────────────────────────
      nixosConfigurations."butbox" = nixpkgs.lib.nixosSystem {
        specialArgs = commonArgs;

        modules = [
          inputs.disko.nixosModules.disko
          ./nix/machines/butbox/configuration.nix

          home-manager.nixosModules.home-manager
          (mkHomeManagerConfig [./nix/machines/butbox/home.nix])
        ];
      };
    };
}
