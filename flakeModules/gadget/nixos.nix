# NixOS module: prepare the gadget base directory.
#
#   imports = [ inputs.gadget.nixosModules.gadget ];
#
# Creates the base directory (`/var/lib/gadget`) owned by root, group `agents`,
# mode `2775` (group-writable + setgid), so that a member of `agents` can
# create the per-project, per-agent directories and run `gadget-bootstrap`.
{
  systemd.tmpfiles.rules = [
    "d /var/lib/gadget 2775 root agents - -"
  ];
}
