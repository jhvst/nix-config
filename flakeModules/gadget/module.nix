{ lib, flake-parts-lib, ... }:

{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      cfg = config.gadget;

      names = map (a: a.name) cfg.agents;
      duplicates = lib.unique (lib.filter (n: lib.count (m: m == n) names > 1) names);

      systemdUtils = import "${pkgs.path}/nixos/lib/utils.nix" {
        inherit lib pkgs;
        config = { };
      };
      systemdOption = systemdUtils.systemdUtils.unitOptions.unitOption;
      systemdToOption = systemdUtils.systemdUtils.lib.toOption;

      inherit (cfg) agents;
    in
    {
      options.gadget = {
        agents = lib.mkOption {
          type = lib.types.listOf (lib.types.submodule (
            { config, ... }:
            {
              options = {
                program = lib.mkOption {
                  type = lib.types.package;
                  description = "Agent CLI package (e.g. pkgs.pi-coding-agent).";
                };

                name = lib.mkOption {
                  type = lib.types.str;
                  default = lib.getName config.program;
                  defaultText = lib.literalExpression "lib.getName config.program";
                  description = ''
                    Agent name, used for the subdirectory and the `gadget <name>`
                    subcommand. Defaults to the package name, and must be unique
                    across `gadget.agents`.
                  '';
                };

                extraPackages = lib.mkOption {
                  type = lib.types.listOf lib.types.package;
                  default = [ ];
                  description = ''
                    Extra packages exposed on this agent's PATH inside the sandbox.
                  '';
                };

                systemdProperties = lib.mkOption {
                  type = lib.types.attrsOf systemdOption;
                  default = { };
                  description = ''
                    Additional or overridden systemd-run properties for this agent.
                  '';
                };

                instructions = lib.mkOption {
                  type = lib.types.lines;
                  default = "";
                  description = ''
                    Extra instructions written to this agent's AGENTS.md in its
                    state directory.
                  '';
                };
              };
            }
          ));
          default = [{ program = pkgs.pi-coding-agent; }];
          description = "The agents exposed through the `gadget` command.";
        };

        project = lib.mkOption {
          type = lib.types.str;
          description = "Project name (the per-project subdirectory).";
        };

        directory = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/gadget";
          readOnly = true;
          description = "Base directory (fixed to /var/lib/gadget).";
        };

      };

      config = {
        packages."gadget" =
          if duplicates != [ ] then
            throw "gadget.agents: duplicate agent name(s): ${lib.concatStringsSep ", " duplicates}. Give one of the colliding agents an explicit `name`."
          else
            pkgs.callPackage ./packages/gadget {
              inherit agents systemdToOption;
              inherit (cfg) project directory;
            };
        packages."gadget-bootstrap" = pkgs.callPackage ./packages/gadget-bootstrap { inherit agents; inherit (cfg) project directory; };
      };
    }
  );
}
