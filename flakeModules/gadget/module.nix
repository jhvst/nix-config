{ lib, flake-parts-lib, ... }:

# flake-parts module: build sandboxed agents (and their bootstrap) for the
# agent packages listed in `perSystem.gadget.agents`.
#
#   {
#     inputs.nix-config.url = "…";
#     outputs = inputs:
#       inputs.flake-parts.lib.mkFlake { inherit inputs; } {
#         imports = [ inputs.nix-config.flakeModules.gadget ];
#         perSystem = { ... }: {
#           gadget.project = "nix-config";
#           gadget.agents = [
#             { program = pkgs.pi-coding-agent; }                       # name -> "pi-coding-agent"
#             { program = pkgs.claude-code; name = "claude-code"; }
#           ];
#         };
#       };
#   }
#
# Adds `packages."gadget"` — `gadget` lists the agents, `gadget <name> [args…]`
# launches one — and `packages."gadget-bootstrap"`, which sets up the layout
# for all agents.
#
# Layout, per `<project>` and agent `<name>`:
#
#   /var/lib/gadget/<project>/<name>/{inbox,outbox}.git   (persistent)
#   /run/gadget/<project>/<name>/                               (state/HOME, tmpfs)
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      cfg = config.gadget;

      names = map (a: a.name) cfg.agents;
      duplicates = lib.unique (lib.filter (n: lib.count (m: m == n) names > 1) names);

      # Eval-time uniqueness check (thrown while evaluating `config`, below).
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
            pkgs.callPackage ./packages/gadget { inherit agents; inherit (cfg) project directory; };
        packages."gadget-bootstrap" = pkgs.callPackage ./packages/gadget-bootstrap { inherit agents; inherit (cfg) project directory; };
      };
    }
  );
}
