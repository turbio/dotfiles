{
  pkgs,
  inventory,
  ...
}:
let
  inv = inventory;

  # a read-only routeros api user that must exist on every device below, all
  # sharing one password. the password is delivered as a host secret (declared
  # in inventory's `secrets` for this vm) and injected at runtime so it never
  # lands in the nix store. see the note by this vm in inventory.nix for the
  # routeros-side setup (enable the api service + create the user).
  apiUser = "prometheus";

  devices = [
    {
      name = "ccr2004";
      address = inv.appliances.ccr2004.lan.ip4;
    }
    {
      name = "crs326";
      address = inv.appliances.crs326.lan.ip4;
    }
    {
      name = "crs305"; # wan-side switch; the 2026-10 fcs/sfp fault lived here
      address = inv.appliances.crs305.wan.ip4;
    }
  ];

  # the full exporter config with a sentinel in place of the password;
  # replace-secret swaps in the real value at runtime (robust to any special
  # characters, unlike sed/envsubst)
  configTemplate = (pkgs.formats.yaml { }).generate "mikrotik-exporter.yml" {
    devices = map (d: {
      inherit (d) name address;
      user = apiUser;
      password = "@MIKROTIK_PASSWORD@";
    }) devices;
    features = {
      optics = true; # sfp dom: rx/tx power + temperature (what we were blind to)
      health = true; # board temperature / supply voltage
      monitor = true; # per-port link rate/status + sfp presence
    };
  };
in
{
  services.prometheus.exporters.mikrotik = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 9436;
    # rendered by the preStart below from configTemplate + the host secret
    configFile = "/run/mikrotik-exporter/config.yml";
  };

  systemd.services.prometheus-mikrotik-exporter = {
    serviceConfig.RuntimeDirectory = "mikrotik-exporter";
    serviceConfig.RuntimeDirectoryMode = "0700";
    preStart = ''
      umask 077
      install -m600 ${configTemplate} /run/mikrotik-exporter/config.yml
      ${pkgs.replace-secret}/bin/replace-secret \
        '@MIKROTIK_PASSWORD@' \
        /run/host-secrets/mikrotik-exporter-password \
        /run/mikrotik-exporter/config.yml
    '';
  };
}
