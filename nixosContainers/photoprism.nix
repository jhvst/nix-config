{ name, hostConfig, port }:

{ lib, ... }:
{
  system.stateVersion = hostConfig.system.stateVersion;

  users.users.${name} = {
    isSystemUser = true;
    uid = hostConfig.users.users.${name}.uid;
    group = "users";
  };

  services.photoprism = {
    address = "0.0.0.0";
    enable = true;
    group = "users";
    inherit port;
    originalsPath = "/photos";
    settings = {
      PHOTOPRISM_ADMIN_USER = name;
    };
    user = name;
  };

  systemd.services.photoprism.serviceConfig = {
    DynamicUser = lib.mkForce false;
    ReadWritePaths = lib.mkForce [ "/var/lib/photoprism" ];
  };

  networking.firewall.allowedTCPPorts = [ port ];
}
