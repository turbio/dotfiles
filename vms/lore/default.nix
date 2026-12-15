{
  repos,
  ...
}:
{
  imports = [ repos.lore.nixosModules.default ];

  # match host turbio (1000:100) and vms/syncthing across the virtiofs mount
  # so syncthing and lore read/write /tank/enc/notes with identical ownership
  services.lore = {
    enable = true;
    listenAddress = "0.0.0.0:8080";
    publicURL = "https://lore.turb.io";
    notesDir = "/tank/enc/notes";
    stateDir = "/var/lib/lore";
    user = "lore";
    group = "users";
    uid = 1000;
  };
}
