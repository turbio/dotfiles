{ ... }:
{
  imports = [ ../../modules/ipmi-exporter.nix ];

  services.prometheus.exporters.ipmi.openFirewall = true;
  services.prometheus.exporters.node = {
    enable = true;
    enabledCollectors = [ "systemd" ];
    listenAddress = "0.0.0.0";
    port = 9100;
    openFirewall = true;
  };
}
