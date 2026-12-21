{
  description = "gadget: sandboxed coding-agent launcher, as a flake-parts module";

  inputs = {
    flake-parts.url = "github:hercules-ci/flake-parts";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs = { self, ... }@inputs:

    inputs.flake-parts.lib.mkFlake { inherit inputs; } {

      systems = [ "x86_64-linux" ];

      imports = [
        ./module.nix
      ];

      flake = {
        flakeModules.gadget = ./module.nix;
        flakeModules.default = ./module.nix;
        nixosModules.gadget = ./nixos.nix;
        nixosModules.default = ./nixos.nix;
        templates.gadget = {
          path = ./templates;
          description = "A gadget project (flake-parts consumer of gadget.flakeModules.gadget)";
        };
      };

      # The gadget flake's own packages (built with its pinned nixpkgs).
      perSystem = { pkgs, ... }: {
        gadget.project = "gadget";
        gadget.agents = [
          { program = pkgs.pi-coding-agent; }
        ];
      };
    };
}
