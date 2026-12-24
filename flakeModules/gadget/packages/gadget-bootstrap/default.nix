{ writeShellScriptBin
, lib
, git
, coreutils
, findutils
, agents
, project
, directory
,
}:

# Idempotently set up the agent-side layout for every agent, for the project
# given at evaluation time. For each agent `<name>` it creates:
#
#   <directory>/<project>/<name>/inbox.git   (read-only inbox)
#   <directory>/<project>/<name>/outbox.git  (group-writable, setgid)
#
# It "compares before it writes": agents that already have both repositories
# are skipped, so it is safe to run from a devShell `shellHook` on every entry.
#
#   nativeBuildInputs = [ pkgs.gadget-bootstrap ];
#   shellHook = pkgs.gadget-bootstrap.shellHook;
let
  names = lib.concatMapStringsSep " " (a: lib.escapeShellArg a.name) agents;

  script = writeShellScriptBin "gadget-bootstrap" ''
    set -eu

    is_git_repo() {
      # --git-dir (not -C) so git does not walk up to a parent repository.
      ${git}/bin/git --git-dir="$1" rev-parse --is-bare-repository >/dev/null 2>&1
    }

    print_push_hint() {
      dir="$1"
      name="$2"
      branch="$(${git}/bin/git symbolic-ref --short HEAD 2>/dev/null || echo main)"
      echo "gadget-bootstrap: push to inbox:"
      echo "  git push $dir/inbox.git HEAD:refs/heads/$branch"
      echo "gadget-bootstrap: fetch from outbox:"
      echo "  git fetch $dir/outbox.git '+refs/heads/*:refs/remotes/$name/*'"
    }

    bootstrap() {
      name="$1"
      dir="${directory}/${project}/$name"

      # compare-before-write: already a pair of git repositories.
      if is_git_repo "$dir/inbox.git" && is_git_repo "$dir/outbox.git"; then
        echo "gadget-bootstrap: '$name' ready ($dir)"
        print_push_hint "$dir" "$name"
        return 0
      fi

      # Refuse to clobber paths that exist but are not git repositories.
      if [ -e "$dir/inbox.git" ] || [ -e "$dir/outbox.git" ]; then
        echo "gadget-bootstrap: $dir/{inbox,outbox}.git exist but are not git repositories; refusing to overwrite" >&2
        return 1
      fi

      echo "gadget-bootstrap: creating $dir"
      ${coreutils}/bin/mkdir -p "$dir"
      ${git}/bin/git init --bare -q "$dir/inbox.git"
      ${git}/bin/git init --bare -q "$dir/outbox.git"

      # Group ownership: readable inbox, group-writable setgid outbox.
      ${coreutils}/bin/chgrp -R agents "$dir" 2>/dev/null || true
      ${coreutils}/bin/chmod -R g+rX "$dir"
      ${coreutils}/bin/chmod -R g+rwX "$dir/outbox.git"
      ${findutils}/bin/find "$dir/outbox.git" -type d -exec ${coreutils}/bin/chmod g+s {} + 2>/dev/null || true

      # Seed the inbox from the current repository, if it has one and is empty.
      if ${git}/bin/git rev-parse --git-dir >/dev/null 2>&1; then
        if ! ${git}/bin/git -C "$dir/inbox.git" rev-parse --verify -q HEAD >/dev/null 2>&1; then
          ${git}/bin/git push --no-verify -q "$dir/inbox.git" "HEAD:refs/heads/main" || true
        fi
      fi

      echo "gadget-bootstrap: done ($dir/{inbox,outbox}.git)"
      print_push_hint "$dir" "$name"
    }

    for name in ${names}; do
      bootstrap "$name"
    done
  '';

  hook = "gadget-bootstrap";
in
lib.extendDerivation true
{
  installationScript = hook;
  shellHook = hook;
}
  script
