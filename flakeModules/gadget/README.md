# gadget

`gadget` is a flake-parts module for running coding agents in a sandboxed
environment with separate inbox/outbox git repositories.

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
            instructions = ''
              Extra project-specific instructions for the agent.
            '';
          }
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
