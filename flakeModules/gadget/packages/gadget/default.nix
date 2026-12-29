{ writeShellScriptBin
, writeText
, lib
, systemd
, symlinkJoin
, agents
, project
, directory
,
}:

# Dispatcher for sandboxed coding agents.
#
#   gadget                 list the agents
#   gadget <name> [args…]  launch the agent named <name>
#
# All agents share the same sandbox; they differ only by their binary and the
# per-agent paths, which mirror the directory layout:
#
#   <directory>/<project>/<name>/outbox.git   (only writable path)
#   /run/<basename directory>/<project>/<name>       (state/HOME, tmpfs)
let
  runDirectory = lib.baseNameOf directory;

  agentsFile = a: writeText "AGENTS.md" ''
    ${builtins.readFile ../../README.md}

    # Workspace paths

    Project: ${project}
    Agent: ${a.name}
    Inbox: ${directory}/${project}/${a.name}/inbox.git
    Outbox: ${directory}/${project}/${a.name}/outbox.git
    State: /run/${runDirectory}/${project}/${a.name}

    ${a.instructions}
  '';

  # Closure of the agent's extra packages, exposed via PATH.
  extraPackagesEnv = a: symlinkJoin {
    name = "gadget-${a.name}-extra-packages";
    paths = a.extraPackages;
  };

  agentPath = a:
    if a.extraPackages == [ ] then
      "/run/current-system/sw/bin"
    else
      "${extraPackagesEnv a}/bin:/run/current-system/sw/bin";

  # One `case` arm per agent, resolving the name to its binary.
  caseArms = lib.concatMapStrings
    (a: ''
      ${lib.escapeShellArg a.name})
        agent_name=${lib.escapeShellArg a.name}
        agent_bin=${lib.escapeShellArg (lib.getExe a.program)}
        agents_file=${lib.escapeShellArg (toString (agentsFile a))}
        agent_path=${lib.escapeShellArg (agentPath a)}
        ;;
    '')
    agents;

  listing = lib.concatMapStringsSep "\n"
    (a: "  echo ${lib.escapeShellArg "  ${a.name}"}")
    agents;
in
writeShellScriptBin "gadget" ''
  set -eu

  if [ "$#" -eq 0 ] || [ "$1" = "-l" ] || [ "$1" = "--list" ]; then
    echo "gadget: available agents:"
  ${listing}
    exit 0
  fi

  case "$1" in
  ${caseArms}
    *)
      echo "gadget: unknown agent '$1'" >&2
      exit 1
      ;;
  esac
  shift

  dir="${directory}/${project}/$agent_name"
  state="/run/${runDirectory}/${project}/$agent_name"

  exec ${systemd}/bin/systemd-run --pty \
    --collect \
    -p CapabilityBoundingSet= \
    -p DynamicUser=yes \
    -p Environment="HOME=$state" \
    -p Environment="PATH=$agent_path" \
    -p Group=agents \
    -p NoNewPrivileges=true \
    -p PrivateDevices=yes \
    -p BindReadOnlyPaths="$agents_file:$state/AGENTS.md" \
    -p PrivateTmp=yes \
    -p ProcSubset=pid \
    -p ProtectHome=yes \
    -p ProtectKernelModules=yes \
    -p ProtectKernelTunables=yes \
    -p ProtectProc=invisible \
    -p ProtectSystem=strict \
    -p ReadWritePaths="$dir/outbox.git" \
    -p RestrictNamespaces=yes \
    -p RestrictSUIDSGID=yes \
    -p RuntimeDirectory="${runDirectory}/${project}/$agent_name" \
    -p RuntimeDirectoryPreserve=yes \
    -p SystemCallErrorNumber=EPERM \
    -p SystemCallFilter="@system-service" \
    -p UMask=0007 \
    -p WorkingDirectory="$state" \
    "$agent_bin" "$@"
''
