{ modulesPath, ... }:
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    ../../modules/netbootable_scratch.nix
  ];

  netboot.macAddresses = [
    "70:10:6f:aa:cd:d0"
    "70:10:6f:aa:cd:d1"

    # onboard 1g
    "1c:98:ec:11:99:c0"
    "1c:98:ec:11:99:c1"
    "1c:98:ec:11:99:c2"
    "1c:98:ec:11:99:c3"
  ];
  netboot.storeImageFormat = "erofs";

  boot.initrd.availableKernelModules = [
    "ehci_pci"
    "ahci"
    "usb_storage"
    "sd_mod"
    "sdhci_pci"
  ];
  boot.initrd.kernelModules = [ ];
  boot.kernelModules = [ "kvm-intel" ];
  boot.extraModulePackages = [ ];
}
