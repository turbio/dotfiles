{ pkgs, inventory, ... }:
let
  # icmp prober modules at larger payloads, with the DF bit set so a big frame
  # is sent whole (no fragmentation masking a large-frame drop). the stock ping
  # exporter above probes at the default ~56 bytes, which sailed through the
  # 2026-10 fault untouched; these would have gone red the instant large frames
  # started dying. keep both the exact-MTU probe (1472+28 = 1500) and a 1400
  # probe to bracket where loss sets in.
  icmp = size: {
    prober = "icmp";
    timeout = "5s";
    icmp = {
      preferred_ip_protocol = "ip4";
      payload_size = size;
      dont_fragment = true;
    };
  };
in
{
  services.prometheus.exporters.ping = {
    enable = true;
    listenAddress = "0.0.0.0";
    settings.targets = inventory.probeTargets;
  };

  services.prometheus.exporters.blackbox = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 9115;
    configFile = (pkgs.formats.yaml { }).generate "blackbox.yml" {
      modules = {
        icmp_1400 = icmp 1400;
        icmp_1472 = icmp 1472;
      };
    };
  };
}
