{ lib, config, outputs, ... }:
let
  hostConfig = outputs.nixosConfigurations.muro.config;
in
{
  system.stateVersion = hostConfig.system.stateVersion;

  users.users.${config.multi-service.user} = {
    isSystemUser = true;
    uid = hostConfig.users.users.${config.multi-service.user}.uid;
    group = "users";
  };

  services.photoprism = {
    address = "0.0.0.0";
    enable = true;
    group = "users";
    port = config.multi-service.port;
    originalsPath = "/photos";
    settings = {
      PHOTOPRISM_ADMIN_USER = config.multi-service.user;
    };
    user = config.multi-service.user;
  };

  systemd.services.photoprism.serviceConfig = {
    DynamicUser = lib.mkForce false;
    ReadWritePaths = lib.mkForce [ "/var/lib/photoprism" ];
  };

  networking.firewall.allowedTCPPorts = [ config.multi-service.port ];
}
