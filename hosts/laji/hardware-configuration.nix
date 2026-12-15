{ modulesPath, ... }:
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    ../../modules/netbootable_scratch.nix
  ];

  netboot.macAddresses = [
    "98:b7:85:23:b8:c8"
    "98:b7:85:23:b8:c9"
    "3c:ec:ef:a0:96:76"
    "3c:ec:ef:a0:96:77"
  ];
  netboot.storeImageFormat = "erofs";
  netboot.formatFirstAvailableDisk = true;

  networking.useNetworkd = true;

  # the 10g sfps
  networking.bonds.bond0 = {
    interfaces = [
      "enp98s0f0"
      "enp98s0f1"
    ];
    driverOptions = {
      mode = "802.3ad";
      miimon = "100";
      lacp_rate = "fast";
      xmit_hash_policy = "layer3+4";
    };
  };
  networking.interfaces.bond0.useDHCP = true;

  systemd.network.networks."40-bond0".dhcpV4Config.RouteMetric = 100;
  systemd.network.networks."40-bond0".ipv6AcceptRAConfig.RouteMetric = 100;
  networking.interfaces.bond0.macAddress = "98:b7:85:23:b8:c8";
}
