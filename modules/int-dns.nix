{
  config,
  lib,
  inventory,
  hostname,
  ...
}:
let
  cfg = config.intDns;
  inv = inventory;
  me = inv.machines.${hostname};
  zone = "int.turb.io";

  q = s: ''"${s}"'';

  lanMachines = lib.filterAttrs (_: m: m ? lan && m.lan ? ip4) inv.machines;

  tsMachines = lib.filterAttrs (
    _: m: !(m ? lan && m.lan ? ip4) && m ? tailscale && m.tailscale ? ip4
  ) inv.machines;

  machineRecords =
    lib.concatLists (
      lib.mapAttrsToList (
        host: m:
        [
          {
            name = "${host}.${zone}";
            ip = m.lan.ip4;
          }
        ]
        ++ lib.mapAttrsToList (label: nic: {
          name = "${label}.${host}.${zone}";
          ip = nic.ip4;
        }) (m.lan.extra or { })
        ++ map (a: {
          name = "${a}.${zone}";
          ip = m.lan.ip4;
        }) (m.dnsAliases or [ ])
      ) lanMachines
    )
    ++ lib.mapAttrsToList (host: m: {
      name = "${host}.${zone}";
      ip = m.tailscale.ip4;
    }) tsMachines;

  vmRecords = lib.mapAttrsToList (name: vm: {
    name = "${name}.${zone}";
    ip = vm.addr.ip4;
    ip6 = vm.addr.ip6;
  }) inv.vms;

  ulaRev = "d.6.b.f.e.7.d.0.3.5.d.f.ip6.arpa";

  localZones = map (n: "${q "${n}."} static") cfg.localNames;
  hasTs = me ? tailscale && me.tailscale ? ip4;
in
{
  options.intDns = {
    enable = lib.mkEnableOption "internal dns resolver";

    # public names that land on our own nginx instead of going out thru the
    # edges. static so a AAAA doesn't fall thru to the public wildcard
    localNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  config = lib.mkIf cfg.enable {
    services.unbound = {
      enable = true;
      settings.server = {
        interface = [
          "127.0.0.1"
          me.lan.ip4
          inv.net.vm.gateway4
        ]
        ++ lib.optional (me ? tailscale && me.tailscale ? ip4) me.tailscale.ip4;
        ip-freebind = "yes";
        access-control = [
          "127.0.0.0/8 allow"
          "${inv.net.lan.cidr4} allow"
          "${inv.net.mgmt.cidr4} allow"
          "${inv.net.vm.cidr4} allow"
          "${inv.net.tailscale} allow"
          "${inv.net.ula} allow"
        ];
        local-zone = [
          "${q "${zone}."} static"
          "${q "42.10.in-addr.arpa."} static"
          "${q "88.168.192.in-addr.arpa."} static"
          "${q "89.168.192.in-addr.arpa."} static"
          "${q "${ulaRev}."} static"
        ]
        ++ localZones;
        local-data =
          map (r: q "${r.name}. A ${r.ip}") (machineRecords ++ vmRecords)
          ++ map (r: q "${r.name}. AAAA ${r.ip6}") vmRecords
          ++ map (n: q "${n}. A ${me.lan.ip4}") cfg.localNames;
        local-data-ptr =
          map (r: q "${r.ip} ${r.name}") (machineRecords ++ vmRecords)
          ++ map (r: q "${r.ip6} ${r.name}") vmRecords;
        access-control-view = lib.optional (hasTs && cfg.localNames != [ ]) "${inv.net.tailscale} tailnet";
      };

      # tailnet peers off the lan can't route to our lan addr, hand em the
      # tailscale one
      settings.view = lib.optional (hasTs && cfg.localNames != [ ]) {
        name = "tailnet";
        view-first = true;
        local-zone = localZones;
        local-data = map (n: q "${n}. A ${me.tailscale.ip4}") cfg.localNames;
      };
    };

    networking.firewall.allowedUDPPorts = [ 53 ];
    networking.firewall.allowedTCPPorts = [ 53 ];
  };
}
