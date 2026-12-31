{ writeShellScriptBin
, writeText
, lib
, systemd
, symlinkJoin
, systemdToOption
, agents
, project
, directory
,
}:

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

  extraPackagesEnv = a: symlinkJoin {
    name = "gadget-${a.name}-extra-packages";
    paths = a.extraPackages;
  };

  agentPath = a:
    if a.extraPackages == [ ] then
      "/run/current-system/sw/bin"
    else
      "${extraPackagesEnv a}/bin:/run/current-system/sw/bin";

  defaultSystemdProperties = a:
    let
      state = "/run/${runDirectory}/${project}/${a.name}";
    in
    {
      CapabilityBoundingSet = "";
      DynamicUser = true;
      Environment = "HOME=${state} PATH=${agentPath a}";
      Group = "agents";
      NoNewPrivileges = true;
      PrivateDevices = true;
      BindReadOnlyPaths = "${agentsFile a}:${state}/AGENTS.md";
      PrivateTmp = true;
      ProcSubset = "pid";
      ProtectHome = true;
      ProtectKernelModules = true;
      ProtectKernelTunables = true;
      ProtectProc = "invisible";
      ProtectSystem = "strict";
      ReadWritePaths = "${directory}/${project}/${a.name}/outbox.git";
      RestrictNamespaces = true;
      RestrictSUIDSGID = true;
      RuntimeDirectory = "${runDirectory}/${project}/${a.name}";
      RuntimeDirectoryPreserve = true;
      SystemCallErrorNumber = "EPERM";
      SystemCallFilter = "@system-service";
      UMask = "0007";
      WorkingDirectory = state;
    };

  systemdProperties = a: defaultSystemdProperties a // a.systemdProperties;

  systemdArgs = a:
    let
      properties = systemdProperties a;
      render = name: value:
        lib.concatMapStrings
          (v: "    -p ${lib.escapeShellArg "${name}=${systemdToOption v}"}\n")
          (if lib.isList value then value else [ value ]);
    in
    lib.concatMapStrings
      (name: render name properties.${name})
      (lib.attrNames properties);

  caseArms = lib.concatMapStrings
    (a: ''
      ${lib.escapeShellArg a.name})
        agent_name=${lib.escapeShellArg a.name}
        agent_bin=${lib.escapeShellArg (lib.getExe a.program)}
        agents_file=${lib.escapeShellArg (toString (agentsFile a))}
        agent_path=${lib.escapeShellArg (agentPath a)}
        systemd_args=(
      ${systemdArgs a}
        )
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
    "''${systemd_args[@]}" \
    "$agent_bin" "$@"
''
