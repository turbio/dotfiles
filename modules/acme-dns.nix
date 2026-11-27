{
  config,
  lib,
  pkgs,
  hostname,
  inventory,
  ...
}:
let
  master = hostname == "aackle";

  ns1Ip = inventory.machines.aackle.tailscale.ip4;
  ns1Host = "ns1.turb.io";
  adminEmail = "hostmaster.turb.io";

  domains = [
    "turb.io"
    "int.turb.io"
    "turbi.ooo"
    "masonclayton.com"
    "nice.meme"
    "molters.xyz"
    "most.moe"
    "the.most.moe"
    "is.the.most.moe"
    "are.the.most.moe"
  ];

  # the dynamic zones. no delegation in the parents, bind is authoritative
  # for both so it just answers from the child
  zones =
    (
      domains
      |> lib.map (domain: {
        name = "_acme-challenge.${domain}";
        dir = domain;
        key = "rfc2136-acme";
        ns = [ ns1Host ];
        records = "";
      })
    )
    ++ [
      # joast keeps this one fresh, see modules/dyndns.nix
      {
        name = "dev.turb.io";
        dir = "dev.turb.io";
        key = "rfc2136-dyndns";
        ns = [
          ns1Host
          "ns2.turb.io"
        ];
        records = "";
      }
    ];
in
{
  networking.firewall.allowedUDPPorts = [ 53 ];
  networking.firewall.allowedTCPPorts = [ 53 ];

  services.bind.extraConfig = ''
    include "${config.age.secrets."rfc2136-acme".path}";
    include "${config.age.secrets."rfc2136-xfer".path}";
    include "${config.age.secrets."rfc2136-dyndns".path}";
  '';
  age.secrets."rfc2136-acme".owner = "named";
  age.secrets."rfc2136-xfer".owner = "named";
  age.secrets."rfc2136-dyndns".owner = "named";
  # the module runs named-checkconf in the sandbox, where neither the agenix
  # keys nor the /var/db/bind zones exist
  services.bind.checkConfig = false;

  imports =
    zones
    |> lib.map (
      zone:

      let
        zonedir = "/var/db/bind/${zone.dir}";
        zonepath = "${zonedir}/${zone.dir}.zone";
        zonefile = pkgs.writeText "${zone.name}.zone" ''
          ${zone.name}. 300 IN SOA ${ns1Host}. ${adminEmail}. 1 21600 3600 259200 300
          ${lib.concatMapStringsSep "\n" (ns: "${zone.name}. 300 IN NS  ${ns}.") zone.ns}
          ${zone.records}
        '';
      in
      {
        # zone file must be writable for allow-update to work
        systemd.services."init-zone-${zone.dir}" = {
          description = "Initialize BIND zone for ${zone.name}";
          wantedBy = [ "bind.service" ];
          before = [ "bind.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            rm -rf "${zonedir}"
            mkdir -p -m 0750 "${zonedir}"
            chown named:named "${zonedir}"
            install -o named -g named -m 0644 ${zonefile} "${zonepath}"
          '';
        };

        services.bind = {
          enable = true;

          zones.${zone.name} = {
            inherit master;

            slaves = [ "key rfc2136-xfer" ];
            masters = [ "${ns1Ip} key rfc2136-xfer" ];

            file = zonepath;
            extraConfig = lib.optionalString master ''
              serial-update-method unixtime;
              notify yes;
              also-notify { ${inventory.machines.backle.tailscale.ip4} key "rfc2136-xfer"; };
              allow-update { key ${zone.key}; };
            '';
          };
        };
      }
    );
}
