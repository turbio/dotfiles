{ config, lib, ... }:
{
  # root is persistent so the overlay can just sit on it
  microvm.writableStoreOverlay = "/nix/.rw-store";

  services.fstrim.enable = true;

  nix.enable = lib.mkForce true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
    "pipe-operators"
  ];

  # turbio's ids on joast, so /media looks the same from both sides
  users.users.user = {
    isNormalUser = true;
    uid = 1000;
    group = "users";
    openssh.authorizedKeys.keys = config.users.users.root.openssh.authorizedKeys.keys;
  };
}
