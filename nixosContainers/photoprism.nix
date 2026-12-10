{ inputs, outputs, lib, ... }:
{
  containers.photoprism-sean = {
    autoStart = true;
    bindMounts = {
      "/photos" = { hostPath = "/home/sean/samba/Pictures"; isReadOnly = true; };
      "/var/lib/photoprism" = { hostPath = "/var/lib/photoprism/sean"; isReadOnly = false; };
    };
    specialArgs = { inherit inputs outputs; };
    config = { ... }: {
      boot.isContainer = true;
      networking.useHostResolvConf = lib.mkForce false;
      imports = outputs.nixosConfigurations.photoprism-sean._module.args.modules;
    };
    forwardPorts = [
      {
        containerPort = 2342;
        hostPort = 2342;
        protocol = "tcp";
      }
    ];
    hostAddress = "10.233.2.1";
    localAddress = "10.233.2.2";
    privateNetwork = true;
  };
}
