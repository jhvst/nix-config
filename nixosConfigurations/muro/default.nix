{ config
, lib
, pkgs
, inputs
, ...
}: {

  fileSystems."/etc/ssh" = lib.mkImageMediaOverride {
    fsType = "btrfs";
    device = "/dev/disk/by-label/bakhal";
    options = [ "subvolid=280" ];
    neededForBoot = true;
  };
  nix.settings.secret-key-files = [ "/var/mnt/bakhal/garage/cache-priv-key" ];

  homeModule = {
    email = true;
  };

  services.hostapd = {
    enable = true;
    radios.wlp6s0 = {
      band = "2g";
      channel = 6;
      countryCode = "FI";
      wifi4 = {
        enable = true;
        capabilities = [ "RX-STBC1" "TX-STBC" ];
      };
      wifi5.enable = false;
      wifi6.enable = false;
      networks.wlp6s0 = {
        ssid = "ath1";
        authentication = {
          mode = "wpa3-sae-transition";
          saePasswords = [{ passwordFile = config.age.secrets."hostapd/ath1".path; }];
          wpaPasswordFile = config.age.secrets."hostapd/ath1".path;
        };
        settings.bridge = "br0";
      };
    };
  };

  systemd.network = {
    enable = true;
    wait-online.anyInterface = true;
    netdevs = {
      "20-br0".netdevConfig = {
        Kind = "bridge";
        Name = "br0";
      };
    };
    networks = {
      "00-br0" = {
        matchConfig.Name = "br0";
        networkConfig.DHCP = "yes";
        address = [ "192.168.25.10/24" ]; # static IP
      };
      "10-wan" = {
        matchConfig.Name = "enp5s0";
        networkConfig = {
          DHCP = "yes";
          IPv6AcceptRA = true;
          IPv6PrivacyExtensions = "prefer-public";
          Bridge = "br0";
        };
        dhcpV6Config = {
          DUIDType = "link-layer";
        };
      };
      "30-wlp6s0" = {
        matchConfig.Name = "wlp6s0";
        linkConfig.Unmanaged = "yes";
      };
    };
  };
  networking = {
    nftables.enable = true;
    hostName = "muro";
    stevenblack.enable = true;
    useDHCP = false;
    wg-quick.interfaces.ponkila.configFile = config.sops.secrets."wireguard/ponkila".path;
  };
  time.timeZone = "Europe/Helsinki";
  services.coredns = {
    enable = false;
    config = ''
      .:1053 {
        forward . 1.1.1.1 {
          health_check 5s
        }
        hosts {
          127.0.0.1 muro.ponkila.nix nix-cache.s3.muro.ponkila.nix nix-cache.web.muro.ponkila.nix
        }
        cache 30
      }
    '';
  };

  boot = {
    initrd.kernelModules = [ "amdgpu" ];
    kernelModules = [ "ntsync" ];
    kernelParams = [
      "boot.shell_on_fail"
      "ip=dhcp"

      "amdgpu.runpm=0" # dGPU sometimes fails to exit sleep
      "amdgpu.ppfeaturemask=0xffffffff"

      "mitigations=off"
      "l1tf=off"
      "mds=off"
      "no_stf_barrier"
      "noibpb"
      "noibrs"
      "nopti"
      "nospec_store_bypass_disable"
      "nospectre_v1"
      "nospectre_v2"
      "tsx=on"
      "tsx_async_abort=off"
    ];
  };

  users = {
    users = {
      juuso = {
        isNormalUser = true;
        uid = 1000;
        group = "juuso";
        extraGroups = [
          "aria2"
          "input"
          "ipfs"
          "video"
          "wheel"
        ];
        openssh.authorizedKeys.keys = [
          "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAILn/9IHTGC1sLxnPnLbtJpvF7HgXQ8xNkRwSLq8ay8eJAAAADHNzaDpzdGFybGFicw== ssh:starlabs"
        ];
        shell = pkgs.fish;
        linger = true;
      };
      sean = {
        isNormalUser = true;
        group = "sean";
        uid = 2000;
      };
      garage = {
        isSystemUser = true;
        group = "garage";
      };
    };
    groups = {
      juuso = {
        gid = 1000;
      };
      sean = {
        gid = 2000;
      };
      garage = { };
    };
  };
  environment.shells = [ pkgs.fish ];

  security = {
    sudo = {
      enable = true;
      wheelNeedsPassword = lib.mkForce false;
    };
  };

  monitoring = {
    enable = true;
    grafana = {
      enable = true;
      address = "127.0.0.1";
    };
    logs = true;
  };
  services.grafana.settings.security.secret_key = "SW2YcwTIb9zpOOhoPsMm";
  services.prometheus = let fp = config.services.prometheus.exporters; in rec {
    exporters = {
      node = {
        enable = true;
        enabledCollectors = [
          "cgroups"
          "cpu"
          "diskstats"
          "filesystem"
          "meminfo"
          "systemd"
          "wifi"
        ];
      };
      smartctl = {
        enable = true;
        user = "root";
      };
    };
    scrapeConfigs =
      let
        defaultConfig = job_name: {
          inherit job_name;
          static_configs = [{ targets = [ "localhost:${port job_name}" ]; }];
        };
        overrides = { };
        port = n: toString fp.${n}.port;
        srapeConfigs' = lib.mapAttrsToList
          (job_name: _: overrides.${job_name} or (defaultConfig job_name))
          exporters; # <- exporters defined above
      in
      srapeConfigs' ++ [
        {
          job_name = "aria2";
          static_configs = [{ targets = [ config.services.aria2_exporter.listenAddress ]; }];
        }
        {
          job_name = "samba";
          static_configs = [{ targets = [ "localhost:9922" ]; }];
        }
      ];
  };
  services.grafana.provision.dashboards.settings.providers = [{
    name = "default";
    options.path = pkgs.linkFarm "grafana-dashboards" [
      { name = "node-exporter.json"; path = inputs.homestaking-infra.packages.x86_64-linux.grafana-dashboard-node-exporter; }
      { name = "smartctl.json"; path = inputs.homestaking-infra.packages.x86_64-linux.grafana-dashboard-smartctl; }
    ];
  }];

  services.openssh = {
    enable = true;
    hostKeys = [{
      path = "/etc/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  environment.systemPackages = with pkgs; [
    garage_2
  ];

  hardware.xpadneo.enable = true;
  services.getty.autologinUser = "juuso";

  systemd.mounts = [
    {
      enable = true;

      description = "local hdd storage";

      what = "/dev/disk/by-label/bakhal";
      where = "/var/mnt/bakhal";
      options = "compress=zstd:2,noatime";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/frigate";
      type = "btrfs";
      options = "subvolid=272";

      before = [ "frigate.service" ];
      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/nvme";
      where = "/home/juuso/Maildir";
      type = "btrfs";
      options = "noatime,subvolid=258";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/ipfs";
      type = "btrfs";
      options = "noatime,subvolid=267";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/aria2";
      type = "btrfs";
      options = "noatime,subvolid=284,compress=zstd";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-id/ata-Samsung_SSD_870_QVO_8TB_S5SSNF0R201250K";
      where = "/var/mnt/SteamLibrary";
      type = "btrfs";
      options = "noatime";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-id/ata-Samsung_SSD_870_QVO_8TB_S5SSNF0R201250K";
      where = "/home/juuso/My Games";
      type = "btrfs";
      options = "subvol=GameSaves/Firaxis";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/bakhal";
      where = "/home/juuso/scratchpad";
      type = "btrfs";
      options = "noatime,compress=zstd,subvol=scratchpad";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/garage";
      type = "btrfs";
      options = "subvol=garage";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = false;

      what = "/dev/disk/by-label/bakhal";
      where = "/home/juuso/.gnupg/trezor";
      type = "btrfs";
      options = "subvol=trezor-gpg";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/papis";
      options = "subvol=papis";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/home/juuso/.local/share/sioyek";
      options = "subvol=sioyek";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-tmpfiles-setup.service" ];
      requires = [ "systemd-tmpfiles-setup.service" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/var/lib/passage";
      options = "subvol=passage";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/home/juuso/samba";
      options = "noatime,compress=zstd,subvol=samba/shares/@juuso";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/home/sean/samba";
      options = "noatime,compress=zstd,subvol=samba/shares/@sean";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/bakhal";
      where = "/var/mnt/snapshots/bakhal";
      options = "noatime,compress=zstd,subvol=@snapshots";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/nvme";
      where = "/var/mnt/snapshots/nvme";
      options = "noatime,compress=zstd,subvol=@snapshots";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;

      what = "/dev/disk/by-id/ata-Samsung_SSD_870_QVO_8TB_S5SSNF0R201250K";
      where = "/var/mnt/snapshots/ssd";
      type = "btrfs";
      options = "noatime,compress=zstd,subvol=@snapshots";

      wantedBy = [ "multi-user.target" ];
    }
    {
      enable = true;
      what = "/dev/disk/by-label/nvme";
      where = "/var/lib/photoprism";
      options = "noatime,compress=zstd,subvol=@photoprism";
      type = "btrfs";

      wantedBy = [ "multi-user.target" ];
    }
  ];

  home-manager.users.juuso = {
    xdg.configFile =
      let
        wireplumber = "wireplumber/wireplumber.conf.d";
      in
      {
        "${wireplumber}/50-default-nodes.conf".text = ''
          default_nodes = {
            Audio/Sink = alsa_output.usb-Schiit_Audio_USB_Modi_Device-00.analog-stereo
          }
        '';
      };
  };

  services.plex = {
    enable = true;
    group = "juuso";
    user = "juuso";
    dataDir = "/var/mnt/bakhal/Plex/.config/Library/Application Support";
    openFirewall = true;
  };

  services.btrbk.instances = {
    Maildir = {
      onCalendar = "daily";
      settings = {
        snapshot_preserve_min = "2d";
        snapshot_preserve = "14d";
        target_preserve_min = "no";
        target_preserve = "14d";

        snapshot_dir = "/var/mnt/snapshots/nvme";
        subvolume."/home/juuso/Maildir".target = "/var/mnt/snapshots/bakhal";
      };
    };
    samba = {
      onCalendar = "daily";
      settings = {
        snapshot_preserve_min = "2d";
        snapshot_preserve = "14d";
        target_preserve_min = "no";
        target_preserve = "14d";

        snapshot_dir = "/var/mnt/snapshots/bakhal";
        subvolume = {
          "/home/juuso/samba" = {
            snapshot_name = "juuso-samba";
            target = "/var/mnt/snapshots/ssd";
          };
          "/home/sean/samba" = {
            snapshot_name = "sean-samba";
            target = "/var/mnt/snapshots/ssd";
          };
        };
      };
    };
  };
  systemd.services."btrbk-samba".unitConfig.RequiresMountsFor = [
    "/home/juuso/samba"
    "/home/sean/samba"
    "/var/mnt/snapshots/bakhal"
    "/var/mnt/snapshots/ssd"
  ];
  systemd.services."btrbk-Maildir".unitConfig.RequiresMountsFor = [
    "/home/juuso/Maildir"
    "/var/mnt/snapshots/bakhal"
    "/var/mnt/snapshots/nvme"
  ];

  services.aria2 = {
    enable = true;
    rpcSecretFile = config.sops.secrets."aria2/rpc".path;
    settings = rec {
      bt-detach-seed-only = true;
      bt-save-metadata = true;
      bt-seed-unverified = true;
      check-integrity = true;
      console-log-level = "warn";
      dht-file-path = "/var/lib/aria2/dht.dat";
      dht-file-path6 = "/var/lib/aria2/dht6.dat";
      file-allocation = "falloc";
      input-file = save-session;
      listen-port = [{ from = 6881; to = 6999; }];
      log-level = "warn";
      max-concurrent-downloads = 100;
      parameterized-uri = true;
      rpc-listen-port = 6800;
      rpc-save-upload-metadata = true;
      save-not-found = false;
      save-session = "/var/lib/aria2/aria2.session";
      save-session-interval = 60;
      seed-ratio = 3.0;
      summary-interval = 60 * 10;
    };
  };
  services.aria2_exporter = {
    enable = true;
    rpcSecretFile = config.services.aria2.rpcSecretFile;
    listenAddress = "localhost:9578";
  };

  services.frigate = {
    enable = false;
    package = pkgs.frigate;
    hostname = "muro.ponkila.intra";
    settings = {
      detectors = {
        coral = {
          type = "edgetpu";
          device = "usb";
        };
      };
      cameras = { };
    };
  };

  services.photoprism = {
    enable = false;
    originalsPath = "/var/mnt/bakhal/Photos";
  };

  systemd.user.services.yarr = {
    enable = true;

    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
      Type = "simple";
    };

    script = ''${pkgs.yarr}/bin/yarr \
      -db /var/mnt/bakhal/yarr/yarr.db \
      -addr [::]:7070
    '';

    wantedBy = [ "default.target" ];
  };

  systemd.services.davmail = {
    enable = true;

    serviceConfig = {
      Restart = "always";
      RestartSec = "5s";
      Type = "simple";
    };

    script = ''${pkgs.davmail}/bin/davmail \
      /var/mnt/bakhal/davmail/davmail.properties
    '';

    wantedBy = [ "multi-user.target" ];
  };

  services.samba = {
    enable = true;
    openFirewall = true;
    nmbd.enable = false;
    winbindd.enable = false;
    settings = {
      global = {
        "guest account" = "nobody";
        "hosts allow" = "0.0.0.0/0";
        "map to guest" = "bad user";
        "netbios name" = "muro";
        "security" = "user";
        "server string" = "muro";
        "smbd profiling level" = "on";
        "workgroup" = "WORKGROUP";
        "access based share enum" = "yes";
        "logging" = "systemd@3";
        "log level" = "3";
      };
      sean = {
        "browseable" = "yes";
        "create mask" = "0600";
        "directory mask" = "0700";
        "force group" = "sean";
        "force user" = "sean";
        "guest ok" = "no";
        "path" = "/home/sean/samba";
        "read only" = "no";
        "valid users" = "sean";
        "vfs objects" = "btrfs io_uring";
      };
      juuso = {
        "browseable" = "yes";
        "create mask" = "0600";
        "directory mask" = "0700";
        "force group" = "juuso";
        "force user" = "juuso";
        "guest ok" = "no";
        "path" = "/home/juuso/samba";
        "read only" = "no";
        "valid users" = "juuso";
        "vfs objects" = "fruit streams_xattr btrfs io_uring";
      };
    };
  };
  services.resolved.settings.Resolve.MulticastDNS = false;
  services.avahi = {
    settings.server.use-ipv6 = false;
    settings.server.allow-interfaces = [ "br0" ];
  };
  systemd.services.prometheus-samba-exporter = {
    enable = true;

    serviceConfig = {
      Restart = "on-failure";
      RestartSec = "5s";
      Type = "simple";
    };

    unitConfig.ConditionPathExists = "/var/cache/samba/smbprofile.tdb";

    script = ''${pkgs.samba}/bin/smb_prometheus_endpoint \
      -a localhost \
      -p 9922 \
      /var/cache/samba/smbprofile.tdb
    '';

    after = [ "samba.target" ];
    bindsTo = [ "samba.target" ];
    wantedBy = [ "samba.target" ];
  };

  sops = with config.users.users; {
    defaultSopsFile = ./secrets/default.yaml;
    secrets."aria2/rpc" = {
      owner = aria2.name;
      inherit (aria2) group;
    };
    secrets."ipfs/PrivKey" = { };
    secrets."frigate/piha" = { };
    secrets."wireguard/ponkila" = { };
    secrets."mbsync/ponkila" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."mbsync/mail.com" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."mbsync/gmail" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."mbsync/oxford" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."davmail/oxford" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."passage/trezor.age" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
    secrets."passage/muro.age" = {
      owner = juuso.name;
      inherit (juuso) group;
    };
  };
  age = {
    identityPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    rekey = {
      agePlugins = [ pkgs.age-plugin-fido2-hmac ];
      hostPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINcjTjYiwE4wU2LzIu8xM+roOnmR4RDWZkAIFJcP4Nld root@muro";
    };
    secrets = {
      "hostapd/ath1" = {
        rekeyFile = ./secrets/agenix/hostpad/ath1.age;
      };
      "garage/environment" = {
        rekeyFile = ./secrets/agenix/garage/environment.age;
        owner = "garage";
        group = "garage";
        mode = "0440";
      };
      "mbsync/kapsi" = {
        rekeyFile = ./secrets/agenix/mbsync/kapsi.age;
        owner = "juuso";
        group = "juuso";
        mode = "0440";
      };
      "mbsync/iki" = {
        rekeyFile = ./secrets/agenix/mbsync/iki.age;
        owner = "juuso";
        group = "juuso";
        mode = "0440";
      };
    };
  };

  systemd.tmpfiles.rules = [
    "Z /var/lib/garage 0760 garage garage -"
    "d /home/juuso/.local 0755 juuso juuso -"
    "d /home/juuso/.local/share 0755 juuso juuso -"
    "d /var/log/smartd 0655 juuso juuso -"
    "z /run/secrets/passage - juuso juuso -"
    "z /var/lib/ipfs/config 0640 ipfs ipfs -"
  ];
  systemd.user.tmpfiles.users.juuso.rules = [
    "z %h/.gnupg 0700 - - -"
  ];
  services.smartd = {
    enable = true;
    extraOptions = [
      "-A /var/log/smartd/"
      "--interval=600"
    ];
  };

  services.kubo = {
    enable = false;
    localDiscovery = true;
    autoMount = true;
    settings = {
      Addresses.API = [
        "/ip4/127.0.0.1/tcp/5001"
      ];
      Addresses.Gateway = [
        "/ip4/0.0.0.0/tcp/4737"
      ];
      API.HTTPHeaders = {
        Access-Control-Allow-Origin = [ "http://127.0.0.1:5001" "https://webui.ipfs.io" ];
        Access-Control-Allow-Methods = [ "PUT" "POST" ];
      };
      Peering = {
        Peers = [{
          ID = "12D3KooWLiaVwjwrgGbxbQ8Zk7qMNMUHhhU5KQyTh93pf1kYnXxU";
          Addrs = [ "/ip4/192.168.76.4/tcp/4001" ];
        }];
      };
    };
  };

  services.garage = {
    enable = true;
    environmentFile = config.age.secrets."garage/environment".path;
    package = pkgs.garage_2;
    settings = {
      data_dir = "/var/lib/garage/data";
      db_engine = "sqlite";
      metadata_dir = "/var/lib/garage/metadata";
      replication_factor = 1;
      rpc_bind_addr = "[::]:3901";
      rpc_public_addr = "127.0.0.1:3901";
      admin = {
        api_bind_addr = "[::]:3903";
      };
      k2v_api = {
        api_bind_addr = "[::]:3904";
      };
      s3_api = {
        s3_region = "garage";
        api_bind_addr = "[::]:3900";
        root_domain = ".s3.muro.ponkila.nix";
      };
      s3_web = {
        bind_addr = "[::]:3902";
        root_domain = ".web.muro.ponkila.nix";
        index = "index.html";
      };
    };
  };
  systemd.services.garage.serviceConfig = {
    DynamicUser = false;
    Group = "garage";
    User = "garage";
  };

  services.caddy = {
    enable = true;
    extraConfig = ''
      s3.muro.ponkila.nix, *.s3.muro.ponkila.nix {
        tls internal
        reverse_proxy localhost:3900 192.168.1.10:3900 {
          health_uri       /health
          health_port      3903
          #health_interval 15s
          #health_timeout  5s
        }
      }

      *.web.muro.ponkila.nix {
        tls internal
        reverse_proxy localhost:3902 192.168.1.10:3902 {
          health_uri       /health
          health_port      3903
          #health_interval 15s
          #health_timeout  5s
        }
      }

      admin.muro.ponkila.nix {
        tls internal
        reverse_proxy localhost:3903 {
          health_uri       /health
          health_port      3903
          #health_interval 15s
          #health_timeout  5s
        }
      }
    '';
  };

  services.uxplay.enable = true;

  system.stateVersion = "26.05";
  containers = {
    photoprism-sean = {
      autoStart = true;
      bindMounts = {
        "/photos" = { hostPath = "/home/sean/samba/Pictures"; isReadOnly = true; };
        "/var/lib/photoprism" = { hostPath = "/var/lib/photoprism/sean"; isReadOnly = false; };
      };
      config = import ../../nixosContainers/photoprism.nix {
        hostConfig = config;
        name = "sean";
        port = 2342;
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
  };

}
