{
  config,
  pkgs,
  lib,
  inventory,
  ...
}:
let
  assignments = import ../../assignments.nix;
  internalIp = assignments.vpn.internal;
  pandoIp = assignments.vpn.hosts.pando.ip;
  gitDir = config.zfs.pools.tank.datasets."enc/git".mountpoint;
  edges = [
    "aackle"
    "backle"
    "cackle"
  ];

in
{
  imports = [
    #../../services/netboot_host.nix - TODO
    #../../services/nix-builders.nix

    ../../modules/ipmi-exporter.nix
    ../../modules/zfs-datasets.nix
    ../../services/turbio-index.nix
    ../../modules/dyndns.nix
    # *.turb.io doesn't cover second-level labels; internal vhosts need the
    # explicit *.int SAN (PLAN.md §4)
    (import ./acme-wildcard.nix {
      domain = "turb.io";
      extraNames = [ "*.int.turb.io" ];
    })
    (import ./acme-wildcard.nix { domain = "turbi.ooo"; })
    (import ./acme-wildcard.nix { domain = "masonclayton.com"; })
    # dns is afraid rn
    #(import ./acme-wildcard.nix { domain = "nice.meme"; })
    (import ./acme-wildcard.nix { domain = "molters.xyz"; })
    (import ./acme-wildcard.nix {
      domain = "most.moe";
      # cert wildcards only cover one label
      extraNames = [
        "*.the.most.moe"
        "*.is.the.most.moe"
        "*.are.the.most.moe"
      ];
    })
  ];

  nix.settings.secret-key-files = [ config.age.secrets."nixcache-key".path ];

  users.users.turbio = {
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPaSIYZYHcTVrctash3bTrayw2D4psofDHsbGZH3BxLP iphone" # TODO(turbio): key management
    ];
  };

  boot.kernelModules = [
    "tcp_bbr"
    "intel-uncore-frequency"
  ];

  # bios lets the mesh scale 1.2-2.4ghz but pcode parks it at 2.4 anyway and
  # that's ~30w at idle. 1.6 is where the curve flattens. hpe firmware hides hwp
  # epp so epb is the only hint hwp gets
  systemd.services.uncore-cap = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      for p in /sys/devices/system/cpu/intel_uncore_frequency/package_*; do
        echo 1600000 > $p/max_freq_khz
      done
      for c in /sys/devices/system/cpu/cpu[0-9]*/power/energy_perf_bias; do
        echo 8 > $c
      done
    '';
  };

  boot.kernelParams = [
    # single tenant, skylake pays dearly for these on every vm exit
    "mitigations=off"
    # guest ram is memfd (shmem), thp for it is a separate knob from anon
    "transparent_hugepage_shmem=advise"
  ];
  boot.kernel.sysctl = {
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_wmem" = "4096 262144 67108864";
    "net.ipv4.tcp_rmem" = "4096 262144 67108864";
    "net.core.wmem_max" = 67108864;
    "net.core.rmem_max" = 67108864;
  };

  # nix daemon ooms first
  systemd = {
    slices."nix-daemon".sliceConfig = {
      ManagedOOMMemoryPressure = "kill";
      ManagedOOMMemoryPressureLimit = "50%";
    };
    services."nix-daemon".serviceConfig.Slice = "nix-daemon.slice";

    services."nix-daemon".serviceConfig.OOMScoreAdjust = 1000;
  };

  nix.settings.log-lines = lib.mkDefault 25;
  nix.daemonCPUSchedPolicy = lib.mkDefault "batch";
  nix.daemonIOSchedClass = lib.mkDefault "idle";
  nix.daemonIOSchedPriority = lib.mkDefault 7;

  nix.nrBuildUsers = 80;

  vmhost.enable = true;
  intDns.enable = true;
  intDns.localNames = [
    "forge.turb.io"
    "lore.turb.io"
  ];

  services.nginx.virtualHosts."lore.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;

    locations."/" = {
      proxyPass = "http://${inventory.vms.lore.addr.ip4}:8080";
      extraConfig = ''
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_cache off;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 300s;
        client_max_body_size 4m;
      '';
    };
  };

  services.nginx.virtualHosts."dots.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";

    locations."/" = {
      proxyPass = "http://${inventory.vms.flippyflops.addr.ip4}:3001";
    };

    extraConfig = ''
      proxy_http_version 1.1;
      chunked_transfer_encoding off;
      proxy_buffering off;
      proxy_cache off;
    '';
  };

  services.nginx.virtualHosts."evaldb.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";

    locations."/" = {
      proxyPass = "http://${inventory.vms.evaldb.addr.ip4}:3005";
      extraConfig = ''
        proxy_set_header Host $host;
      '';
    };

    extraConfig = ''
      proxy_http_version 1.1;
      chunked_transfer_encoding off;
      proxy_buffering off;
      proxy_cache off;
    '';
  };

  # lan-resident server: dns comes from the ccr (which forwards int zones to
  # unbound here), never from magicdns — tailscale's ~. claim would capture
  # every query and leak them to public dns (.lan breaks, int names get the
  # public wildcard hack)
  services.tailscale.extraSetFlags = [ "--accept-dns=false" ];

  environment.enableAllTerminfo = true; # test

  services.nginx.virtualHosts."forge.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;

    # tailnet + lan only. the edges still dnat :443 here but they masquerade
    # out tailscale0 so public reqs show up as the edges ts addrs. no ts v6
    # allow, the edges v6 addrs aren't in inventory to deny
    extraConfig = ''
      ${lib.concatMapStrings (e: "deny ${inventory.machines.${e}.tailscale.ip4};\n") edges}
      allow ${inventory.net.tailscale};
      allow ${inventory.net.lan.cidr4};
      allow ${inventory.net.vm.cidr4};
      allow ${inventory.net.vm.ula};
      allow 127.0.0.1;
      deny all;
    '';

    locations."/" = {
      proxyPass = "http://${inventory.vms.forgejo.addr.ip4}:3300";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        client_max_body_size 512M;
      '';
    };
  };

  zfs.pools.tank.datasets = {
    "enc/media" = {
      perms.owner = "jellyfin";
      perms.group = "media";
      perms.mode = "775";
      properties.sync = "standard";
      properties.sharenfs = "rw=@${internalIp}:192.168.0.0/16,async";
    };
    "enc/jellyfin" = {
      perms.owner = "jellyfin";
      perms.group = "media";
      perms.mode = "775";
      properties.sync = "standard";
      properties.sharenfs = "rw=@${internalIp}:192.168.0.0/16,async";
    };
    "enc/photos" = {
      properties.sync = "standard";
      properties.sharenfs = "rw=@${internalIp}:192.168.0.0/16,async";
    };
    "enc/git" = {
      perms.owner = "git";
      perms.group = "git";
      perms.mode = "750";
    };
  };

  # uid/gid pinned to what the enc/git data has always carried (the ballos
  # git user) and what vms/cgit pins its git group to (976): the dataset
  # travels between hosts and into the cgit vm by raw ids, so a dynamically
  # allocated uid here silently locks the vm out (joast's 997 did exactly
  # that when the pool moved — cgit served 404s for every repo)
  users.users.git = {
    isSystemUser = true;
    group = "git";
    home = gitDir;
    createHome = false;
    uid = 977;
    # ssh push for the cgit-served repos: same keys as turbio, jailed to
    # git plumbing by git-shell. home is the dataset root, so the remote is
    #   git@joast.int.turb.io:repositories/<repo>.git
    # (git@git.turb.io won't work: that name resolves to the edges, which
    # don't pass :22 anywhere). cgit picks pushes up on the next page
    # load — it scans per request through the read-only mount.
    shell = "${pkgs.git}/bin/git-shell";
    openssh.authorizedKeys.keys = config.users.users.turbio.openssh.authorizedKeys.keys;
  };
  users.groups.git.gid = 976;

  environment.etc.gitconfig.text = ''
    [safe]
      directory = *
  '';

  # immich lives in vms/immich (cut over 2026-07-31, data migrated).
  # leftovers on disk, remove later (turbio): tank/enc/immich (the old
  # library — the vm's copy reflink-shares its blocks, so destroying frees
  # little until both diverge) and the `immich` db in ballos postgres.

  # cgit lives in vms/cgit (cut over 2026-07-31), reading enc/git through a
  # read-only mount; the git user/group and dataset stay host-owned here
  services.nginx.virtualHosts."git.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;

    locations."/" = {
      proxyPass = "http://${inventory.vms.cgit.addr.ip4}:80";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
      '';
    };
  };

  # radicle lives in vms/radicle: the vm serves the explorer + httpd api on
  # :80; the p2p port is dnat-ed straight to the vm by the edges
  # services.nginx.virtualHosts."radicle.turb.io" = {
  #   forceSSL = true;
  #   useACMEHost = "turb.io";
  #   http2 = true;
  #
  #   locations."/" = {
  #     proxyPass = "http://${inventory.vms.radicle.addr.ip4}:80";
  #     extraConfig = ''
  #       proxy_set_header Host $host;
  #       proxy_set_header X-Real-IP $remote_addr;
  #       proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  #       proxy_set_header X-Forwarded-Proto $scheme;
  #     '';
  #   };
  # };

  services.nginx.virtualHosts."colotop.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;
    locations."/".proxyPass = "http://127.0.0.1:8080";
  };

  services.nginx.virtualHosts."fins.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;
    locations."/".proxyPass = "http://127.0.0.1:7145";
  };

  # nginx has PrivateTmp so a socket in /tmp is invisible to it. listener
  # (run as turbio) binds /run/disturbioed/sock and has to leave it
  # group writable, umask 007 or chmod 660
  systemd.tmpfiles.rules = [ "d /run/disturbioed 0750 turbio nginx -" ];
  services.nginx.virtualHosts."dis.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;
    locations."/".proxyPass = "http://unix:/run/disturbioed/sock";
  };

  services.nginx.virtualHosts."nibble.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";
    http2 = true;
    extraConfig = ''
      client_max_body_size 100m;
    '';
    locations."/".proxyPass = "http://${inventory.vms.bigbuild.addr.ip4}:8081";
  };

  security.acme.certs."nice.meme".email = "nicememe@nice.meme";
  security.acme.certs."www.nice.meme".email = "nicememe@nice.meme";
  services.nginx.virtualHosts."www.nice.meme" = {
    http2 = true;
    forceSSL = true;
    enableACME = true;

    locations."/" = {
      return = "302 https://nice.meme$request_uri";
    };
  };

  services.nginx.virtualHosts."nice.meme" = {
    http2 = true;
    forceSSL = true;
    enableACME = true;
    root = ./nice.meme;
    extraConfig = ''
      error_page 404 = @fsfallback;
      charset utf-8;
    '';

    locations."@fsfallback" = {
      root = "/tank/enc/http/$host";
      extraConfig = ''
        try_files $uri @spafallback;
      '';
    };
    locations."@spafallback" = {
      extraConfig = ''
        try_files /index.html =404;
      '';
    };

    locations."/" = {
      root = ./nice.meme;
    };

    locations."/reddit/" = {
      proxyPass = "http://127.0.0.1:8085/";
    };

    locations."= /reddit" = {
      return = "302 /reddit/";
    };

    locations."/vids" = {
      return = "302 /vids/";
    };

    locations."/vids/" = {
      proxyPass = "http://${inventory.vms.vibes.addr.ip4}:80";
    };

    locations."/c/" = {
      proxyPass = "http://${inventory.vms.vibes.addr.ip4}:80";
    };

    locations."/media/" = {
      proxyPass = "http://${inventory.vms.vibes.addr.ip4}:80";
    };
  };

  services.nginx.virtualHosts."turbi.ooo" = {
    forceSSL = true;
    useACMEHost = "turbi.ooo";
    root = pkgs.writeTextDir "index.html" ''
      wow

      what a deal
    '';
    extraConfig = ''
      error_page 404 = @fsfallback;
    '';
    locations."@fsfallback" = {
      root = "/tank/enc/http/$host";
      extraConfig = ''
        try_files $uri =404;
      '';
    };
  };

  services.nginx.virtualHosts."masonclayton.com" = {
    forceSSL = true;
    useACMEHost = "masonclayton.com";
    root = pkgs.writeTextDir "index.html" ''
      heyo
    '';
    extraConfig = ''
      error_page 404 = @fsfallback;
    '';
    locations."@fsfallback" = {
      root = "/tank/enc/http/$host";
      extraConfig = ''
        try_files $uri =404;
      '';
    };
  };

  # dug outta the wayback machine. the real site was always at dogs.are.the,
  # root and everything else just points there
  services.nginx.virtualHosts."most.moe" = {
    serverAliases = [ "*.most.moe" ];
    forceSSL = true;
    useACMEHost = "most.moe";
    locations."/".return = "302 https://dogs.are.the.most.moe$request_uri";
  };
  services.nginx.virtualHosts."dogs.are.the.most.moe" = {
    forceSSL = true;
    useACMEHost = "most.moe";
    root = ./most.moe;
  };
  # was the root page (and every wildcard) in nov 2015
  services.nginx.virtualHosts."flowey.is.the.most.moe" = {
    forceSSL = true;
    useACMEHost = "most.moe";
    root = ./flowey.is.the.most.moe;
  };

  services.nginx.virtualHosts."molters.xyz" = {
    forceSSL = true;
    useACMEHost = "molters.xyz";
    extraConfig = ''
      resolver 127.0.0.53;
      set $zote_url "http://zote.int.turb.io";
    '';
    locations."/" = {
      extraConfig = ''
        proxy_pass $zote_url;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
      '';
    };
  };
  services.nginx.virtualHosts."*.molters.xyz" = {
    forceSSL = true;
    useACMEHost = "molters.xyz";
    extraConfig = ''
      resolver 127.0.0.53;
      set $zote_url "http://zote.int.turb.io";
    '';
    locations."/" = {
      extraConfig = ''
        proxy_pass $zote_url;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
      '';
    };
  };

  users.users.jellyfin = {
    isSystemUser = true;
    group = "media";
    uid = 996;
  };
  users.groups.media = {
    gid = 994;
  };

  users.users.molters = {
    isSystemUser = true;
    group = "molters";
    uid = 1100;
    home = "/tank/enc/molters";
  };
  users.groups.molters = {
    gid = 1100;
  };

  networking.nat = {
    enable = true;
    internalInterfaces = [
      "ve-*"

      # tailscale0 needs masquerade for peers using ballos as an exit node
      "tailscale0"
    ];
    externalInterface = "bond0";
    enableIPv6 = true;
  };

  networking.wireguard.enable = true;
  networking.wireguard.interfaces = { };

  zfs.pools.tank.datasets = {
    "enc/misc" = {
      properties.sync = "disabled";
      properties.sharenfs = "rw=@${internalIp}:192.168.0.0/16,async";
    };
    "enc/notes" = {
      perms.owner = "turbio";
      perms.group = "users";
      perms.mode = "770";
      properties = {
        sync = "standard";
        atime = "off";
        compression = "lz4";
      };
    };
    "enc/molters" = {
      properties.sync = "standard";
      properties.sharenfs = "rw=@192.168.0.0/16,async,no_root_squash";
      perms.owner = "molters";
      perms.group = "molters";
      perms.mode = "750";
    };
  };

  nix.settings.system-features = [
    "gccarch-armv7-a"
  ];
  boot.binfmt.emulatedSystems = [
    "aarch64-linux"
    "armv7l-linux"
    "i686-linux"
  ];

  security.acme.acceptTerms = true;

  services.nginx.virtualHosts."nixcache.turb.io" = {
    addSSL = true;
    useACMEHost = "turb.io";
    # the internal name (inventory dnsAliases) — lan machines substitute
    # from here directly, skipping the cloud-edge hairpin (bench
    # 2026-07-31: ~6x throughput, ~3x latency). cert SAN *.int.turb.io
    # covers it.
    serverAliases = [ "nixcache.int.turb.io" ];

    root = "/tank/enc/nixcache";

    locations."/nar/" = {
      extraConfig = ''
        open_file_cache          max=1000 inactive=20s;
        open_file_cache_valid    30s;
        open_file_cache_min_uses 2;
        open_file_cache_errors   on;
      '';
    };

    extraConfig = ''
      sendfile on;
      tcp_nopush on;
      tcp_nodelay on;

      keepalive_timeout 65;
      keepalive_requests 1000;

      gzip off;

      autoindex off;
    '';
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.firewall.enable = true;

  services.zfs.autoScrub.enable = true;
  services.sanoid = {
    enable = true;
    datasets = {
      # every stateful vm's /var (recursive picks up new vms automatically)
      "${inventory.storage.pool}/${inventory.storage.vmsDataset}" = {
        recursive = true;
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
      "tank/enc/misc" = {
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
      "tank/enc/notes" = {
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
      "tank/enc/code" = {
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
      "tank/enc/photos" = {
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
      "tank/enc/backups" = {
        hourly = 24;
        daily = 30;
        monthly = 12;

        autosnap = true;
        autoprune = true;
      };
    };
  };

  networking.nftables = {
    enable = true;
    ruleset = "";
  };

  networking.firewall.allowedUDPPorts = [
    111
    2049
    10809
    5201
  ];
  networking.firewall.allowedTCPPorts = [
    111
    2049
    10809
    5201
  ];
  services.nfs.server = {
    enable = true;
  };

  services.nginx = {
    defaultListenAddresses = [
      "[::]"
      "0.0.0.0"
    ];

    enable = true;

    workerProcesses = 32;
    appendConfig = ''
      worker_rlimit_nofile 2048;
    '';

    eventsConfig = ''
      worker_connections 1024;
    '';

    recommendedGzipSettings = true;
    recommendedBrotliSettings = true;
    recommendedTlsSettings = true;
    recommendedOptimisation = true;

    # todo: breaks grafana
    # recommendedProxySettings = true;

    statusPage = true; # for prom metrics
    enableReload = true;
    appendHttpConfig = ''
      error_log stderr;
      log_format vhosts '$host $remote_addr - $remote_user [$time_local] '
                        '"$request" $status $body_bytes_sent "$http_referer" '
                        '"$http_user_agent" '
                        'rt=$request_time ';
      access_log syslog:server=unix:/dev/log vhosts;
      access_log /var/log/nginx/access.log vhosts;
    '';
  };

  # vpn internal traffic to us
  services.nginx.virtualHosts."ctrl.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";

    locations."/" = {
      proxyPass = "http://${pandoIp}";
      extraConfig = ''
        proxy_set_header Host $host;
      '';

    };
  };
  services.nginx.virtualHosts."graph.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";

    locations."/" = {
      proxyPass = "http://${pandoIp}";
      extraConfig = ''
        proxy_set_header Host $host;
      '';
    };
    locations."/ws" = {
      proxyPass = "http://${pandoIp}";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 86400;
      '';
    };

  };
  # syncthing lives in vms/syncthing (cut over 2026-08-28), reading the
  # same datasets through virtiofs mounts at their host paths. its gui is
  # the vm's own name — http://syncthing.int.turb.io — with a real password
  # instead of the ip-allowlisted sync.int.turb.io vhost that used to sit
  # here (a vhost-only int name, so NXDOMAIN since M3 anyway). leftovers on
  # disk, remove later (turbio): /tank/enc/misc/config, the old config dir
  # — the cert/key are secrets/syncthing-{cert,key}.age now and the sqlite
  # index moved to the vm's blk volume

  services.nginx.virtualHosts = {
    "graf.turb.io" = {
      forceSSL = true;
      useACMEHost = "turb.io";

      locations."/" = {
        proxyPass = "http://${inventory.vms.grafana.addr.ip4}:3000";
        extraConfig = ''
          proxy_set_header Host $host;
        '';
      };

      locations."/api/live/" = {
        proxyPass = "http://${inventory.vms.grafana.addr.ip4}:3000";
        extraConfig = ''
          proxy_http_version 1.1;
          proxy_set_header Upgrade $http_upgrade;
          proxy_set_header Connection $connection_upgrade;
          proxy_set_header Host $host;
        '';
      };
    };
  };

  zfs.pools.tank.datasets = {
    "enc/webcamlog" = { };
    "enc/webcamlog-archive" = { };
  };
  systemd.timers."auto-archive-webcam" = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "daily";
      Unit = "auto-archive-webcam.service";
    };
  };
  systemd.services.auto-archive-webcam = {
    path = [
      pkgs.rsync
    ];
    serviceConfig.Type = "oneshot";
    script = ''
      rsync -av \
        ${config.zfs.pools.tank.datasets."enc/webcamlog".mountpoint}/ \
        ${config.zfs.pools.tank.datasets."enc/webcamlog-archive".mountpoint} \
        --exclude=".*" \
        --remove-source-files
    '';
  };

  power.ups = {
    enable = true;
    mode = "standalone";
    upsmon.enable = false;
    ups.ups0 = {
      driver = "usbhid-ups";
      port = "auto";
      description = "CyberPower CP2000PFCRM2U";
      directives = [
        "vendorid = 0764"
        "serial = CYWQY7003869"
      ];
    };
    ups.ups1 = {
      driver = "usbhid-ups";
      port = "auto";
      description = "CyberPower CP2000PFCRM2U";
      directives = [
        "vendorid = 0764"
        "serial = CYWQY7003858"
      ];
    };
  };

  # 0.15.0 returns HTTP 500 for our SAS disks (unregistered verify metrics).
  nixpkgs.overlays = [
    (final: prev: {
      prometheus-smartctl-exporter = prev.prometheus-smartctl-exporter.overrideAttrs {
        version = "0.14.0";
        src = final.fetchFromGitHub {
          owner = "prometheus-community";
          repo = "smartctl_exporter";
          tag = "v0.14.0";
          hash = "sha256-9woQgqkPYKMu8p35aeSv3ua1l35BuMzFT4oCVpmyG2E=";
        };
        vendorHash = "sha256-bDO7EgCjmObNaYHllczDKuFyKTKH0iCFDSLke6VMsHI=";
      };
    })
  ];

  services.prometheus.exporters = {
    # exporters bind 0.0.0.0 but the firewall admits nothing beyond what the
    # inventory machine-ballos grants generate (the prometheus vm scrapes
    # them at ballos's lan address)
    nut = {
      enable = true;
      listenAddress = "0.0.0.0";
      nutVariables = [
        "battery.charge"
        "battery.runtime"
        "battery.voltage"
        "battery.voltage.nominal"
        "input.voltage"
        "input.voltage.nominal"
        "output.voltage"
        "ups.load"
        "ups.realpower"
        "ups.power"
        "ups.status"
      ];
    };
    process = {
      enable = true;
      settings.process_names = [
        # { name = "{{.Matches.Wrapped}} {{ .Matches.Args }}"; cmdline = [ "^/nix/store[^ ]*/(?P<Wrapped>[^ /]*) (?P<Args>.*)" ]; }
        {
          name = "{{.Comm}}";
          cmdline = [ ".+" ];
        }
      ];
      listenAddress = "0.0.0.0";
    };
    zfs = {
      enable = true;
      listenAddress = "0.0.0.0";
    };
    wireguard = {
      enable = true;
    };
    ping = {
      enable = true;
      listenAddress = "0.0.0.0";
      settings.targets = inventory.probeTargets;
    };
    nginxlog = {
      enable = true;
      group = "nginx";
      settings = {
        namespaces = [
          {
            name = "local";
            format = ''$host $remote_addr - $remote_user [$time_local] "$request" $status $body_bytes_sent "$http_referer" "$http_user_agent" rt=$request_time'';
            source = {
              files = [ "/var/log/nginx/access.log" ];
            };
            relabel_configs = [
              (
                let
                  vhostNames = builtins.attrNames config.services.nginx.virtualHosts;
                  escapeRegex = lib.replaceStrings [ "." ] [ "\\." ];
                  exactVhosts = builtins.filter (n: !(lib.hasPrefix "*" n) && n != "_") vhostNames;
                  wildcardVhosts = builtins.filter (lib.hasPrefix "*.") vhostNames;
                  # nginx prefers the longest wildcard match; sort by length desc
                  wildcardsByLength = lib.sort (a: b: lib.stringLength a > lib.stringLength b) wildcardVhosts;
                in
                {
                  target_label = "host";
                  from = "host";
                  matches =
                    (map (n: {
                      regexp = "^${escapeRegex n}$";
                      replacement = n;
                    }) exactVhosts)
                    ++ (map (w: {
                      regexp = "^.+${escapeRegex (lib.removePrefix "*" w)}$";
                      replacement = w;
                    }) wildcardsByLength)
                    ++ [
                      {
                        regexp = ".*";
                        replacement = "_";
                      }
                    ];
                }
              )
            ];
            histogram_buckets = [
              0.005
              0.01
              0.025
              0.05
              0.1
              0.25
              0.5
              1
              2.5
              5
              10
            ];
          }
        ];
      };
    };
    nginx = {
      enable = true;
    };
    smartctl = {
      enable = true;
    };
    /*
      json = {
        enable = true;
        configFile = pkgs.writeText "json-exporter-config" ''
          modules:
            comed:
              metrics:
              - name: comed
                type: object
                path: '{ [*] }'
                values:
                  price_per_kwh: '{ .price }'
                  millis_utc: '{ .millisUTC }'
        '';
      };
    */
    node = {
      enable = true;
      enabledCollectors = [ "systemd" ];
      listenAddress = "0.0.0.0";
      port = 9100;
    };
  };

  #boot.uki.settings.UKI.Cmdline = "init=${config.system.build.toplevel}/init ${toString config.boot.kernelParams}";
  #boot.loader.external = let arch = pkgs.stdenv.hostPlatform.efiArch; in {
  #  enable = true;
  #  installHook = pkgs.writeScript "install-bootloader" ''
  #    cp ${pkgs.systemd}/lib/systemd/boot/efi/systemd-boot${arch}.efi /efi/EFI/BOOT/BOOT${lib.toUpper arch}.EFI

  #  ''

  #    #echo ${config.system.build.uki}
  #    #cp ${config.system.build.uki}/${config.system.boot.loader.ukiFile} /efi/EFI/Linux/${config.system.boot.loader.ukiFile}
  #  ;
  #};

  services.postgresql.package = pkgs.postgresql_16;

  # buildbot (master, worker, and its postgres) lives in vms/buildbot — cut
  # over 2026-07-30, builds now run inside the vm. this vhost terminates tls
  # and mirrors the three locations the buildbot-nix module tunes on the
  # vm's own nginx. ledger: ballos postgres still carries the old unused
  # `buildbot` db.
  services.nginx.virtualHosts."ci.turb.io" = {
    forceSSL = true;
    useACMEHost = "turb.io";

    locations."/" = {
      proxyPass = "http://${inventory.vms.buildbot.addr.ip4}:80";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_connect_timeout 120s;
        proxy_send_timeout 120s;
        proxy_read_timeout 120s;
      '';
    };
    locations."/sse" = {
      proxyPass = "http://${inventory.vms.buildbot.addr.ip4}:80/sse";
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_buffering off;
      '';
    };
    locations."/ws" = {
      proxyPass = "http://${inventory.vms.buildbot.addr.ip4}:80/ws";
      proxyWebsockets = true;
      extraConfig = ''
        proxy_set_header Host $host;
        proxy_read_timeout 6000s;
      '';
    };
  };
}
