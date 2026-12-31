# gadget

`gadget` is a flake-parts module for running coding agents in a sandboxed
environment with separate inbox/outbox git repositories. It builds sandboxed
agents (and their bootstrap) from the agent packages listed in
`perSystem.gadget.agents`.

## Usage

```nix
{
  inputs.gadget.url = "github:jhvst/nix-config?dir=flakeModules/gadget";

  outputs = { self, gadget, flake-parts, ... }@inputs:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];

      imports = [ gadget.flakeModules.gadget ];

      perSystem = { pkgs, config, ... }: {
        gadget.project = "myproject";
        gadget.agents = [
          {
            program = pkgs.pi-coding-agent;
            extraPackages = [ pkgs.sox ];
            instructions = ''
              Extra project-specific instructions for the agent.
            '';
          }
          { program = pkgs.claude-code; name = "claude-code"; extraPackages = [ pkgs.sox ]; }
        ];

        devShells.default = pkgs.mkShell {
          nativeBuildInputs = [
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
```

The module adds:

- `packages.gadget` — `gadget` lists the agents, `gadget <name> [args…]`
  launches one.
- `packages.gadget-bootstrap` — sets up the layout for all agents.

### Agents

`gadget.agents` is a list of agent definitions:

- `program` — agent CLI package (e.g. `pkgs.pi-coding-agent`).
- `name` — agent name, used for the subdirectory and the `gadget <name>`
  subcommand. Defaults to the package name and must be unique across
  `gadget.agents`.
- `extraPackages` — extra packages exposed on the agent's `PATH` inside the
  sandbox, built as a closure and prepended to `/run/current-system/sw/bin`.
- `systemdProperties` — additional or overridden `systemd-run -p` properties
  for the sandbox (for example `CapabilityBoundingSet` or `AmbientCapabilities`).
- `instructions` — extra instructions written to this agent's `AGENTS.md` in
  its state directory.

## Layout

For a project `<project>` and agent `<agent>`:

```text
/var/lib/gadget/<project>/<agent>/inbox.git   read-only input repository
/var/lib/gadget/<project>/<agent>/outbox.git  writable output repository
/run/gadget/<project>/<agent>/                state/HOME, tmpfs
```

`gadget-bootstrap` creates the persistent layout and seeds `inbox.git` from
the current repository. `gadget <agent>` launches the agent in a hardened
`systemd-run` sandbox.

Each launch places a read-only `AGENTS.md` in the agent's state directory.
It contains this README, the workspace paths, and the agent's `instructions`.

## Moving changes

Push the current branch to the inbox:

```bash
git push /var/lib/gadget/<project>/<agent>/inbox.git HEAD:refs/heads/<branch>
```

Fetch all branches from the outbox using the agent name as the remote-tracking
namespace:

```bash
git fetch /var/lib/gadget/<project>/<agent>/outbox.git \
  '+refs/heads/*:refs/remotes/<agent>/*'
```

The devShell prints the exact commands for the configured project and agents.
