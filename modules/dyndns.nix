{
  config,
  pkgs,
  inventory,
  ...
}:
let
  name = "dev.turb.io";
  ns1 = inventory.machines.aackle.tailscale.ip4;
in
{
  age.secrets."rfc2136-dyndns" = { };

  systemd.services.dyndns = {
    path = [ pkgs.dig ];
    serviceConfig.Type = "oneshot";
    script = ''
      set -euo pipefail

      # the att address, dynamic and shared by the whole house. the ccr hands
      # :22/:80/:443 on it to bigdev
      # TODO(turbio): aaaa. bigdev only has a ula and the ccr nat66s wan v6 to
      # it from its own address, so this'd have to publish the ccr's address
      v4=$(dig -4 +short myip.opendns.com @resolver1.opendns.com)
      [ -n "$v4" ]

      cur4=$(dig +short ${name} A @${ns1} || true)
      if [ "$cur4" = "$v4" ]; then
        exit 0
      fi

      echo "updating ${name}: $v4"
      nsupdate -k ${config.age.secrets."rfc2136-dyndns".path} <<EOF
      server ${ns1}
      zone ${name}
      update delete ${name}. A
      update delete ${name}. AAAA
      update add ${name}. 60 A $v4
      send
      EOF
    '';
  };

  systemd.timers.dyndns = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "1min";
      OnUnitActiveSec = "5min";
    };
  };
}
