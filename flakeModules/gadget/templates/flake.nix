{
  description = "A gadget project: sandboxed coding agents for this repository";

  inputs = {
    gadget.url = "github:jhvst/nix-config?dir=flakeModules/gadget";
    flake-parts.url = "github:hercules-ci/flake-parts";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs = { self, gadget, flake-parts, ... }@inputs:

    flake-parts.lib.mkFlake { inherit inputs; } {

      systems = [ "x86_64-linux" "aarch64-linux" ];

      imports = [
        gadget.flakeModules.gadget
      ];

      perSystem = { pkgs, config, system, ... }: {
        # Allow unfree packages (e.g. claude-code) in this flake's nixpkgs.
        _module.args.pkgs = import inputs.nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };

        gadget.project = "myproject";
        gadget.agents = [
          { program = pkgs.pi-coding-agent; }
          { program = pkgs.claude-code; name = "claude-code"; }
        ];

        # `nix develop` -> `gadget-bootstrap` on entry; `gadget` to launch.
        devShells.default = pkgs.mkShell {
          nativeBuildInputs = with pkgs; [
            config.packages.gadget
            config.packages.gadget-bootstrap
          ];
          shellHook = ''
            ${config.packages.gadget-bootstrap.shellHook}
          '';
        };
      };
    };
}
