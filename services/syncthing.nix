{
  config,
  options,
  lib,
  inventory,
  ...
}:
let
  cfg = config.services.syncthing;
  host = config.networking.hostName;
  # hosts have agenix, microvms get certs via /run/host-secrets instead
  isHost = options ? age;

  allFolders = [
    "photos"
    "code"
    "notes"
    "clips"
    "webcamlog"
  ];

  defaultPaths = {
    photos = "~/Pictures/photos";
    code = "~/src";
    notes = "~/notes";
    clips = "~/Pictures/clip";
    webcamlog = "~/Pictures/webcamlog";
  };

  # new host: add entries to secrets/secrets.nix, `nix run .#syncthing-gen-key -- <host>`,
  # add to peers here, then `services.syncthing.enable = true`
  peers = {
    syncthing = {
      id = "6SH2YN7-U5D7HOJ-NE4QYNS-E3MIXKO-XIWYIUA-TZBEAHU-4LH3XFK-VHLBGAQ";
      addresses = [
        "tcp://[${inventory.vms.syncthing.addr.ip6}]:22000"
        "tcp://${inventory.vms.syncthing.addr.ip4}:22000"
      ];
      folders = allFolders;
    };
    curly = {
      id = "CIVDHUC-7N4ASZ6-DSOFH3X-NPI3TQA-7SDUNV4-JFSUDEC-GRPFWEA-GRXLIQJ";
      folders = allFolders;
    };
    itoh = {
      id = "YL2VOWW-XXW6YEW-GU6MD5H-LNYGDCU-3W7Q6LA-TR6ZGUW-O5U3JWJ-PPQADQJ";
      folders = [
        "code"
        "notes"
        "clips"
        "webcamlog"
      ];
    };
    misery = {
      id = "74YK5KV-PFRAX7C-GJRHPLX-KBTRKGG-RXNPBXB-VRFGCY4-RPY4S5F-GELEMAM";
      folders = allFolders;
    };
    gero = {
      id = "GOL62KY-JI4LNIQ-73LQB46-N5PDIXH-FSRZVDJ-TKIR5G3-FPRRZ3T-SBR5SA3";
      addresses = [ ];
      folders = allFolders;
    };
    iphone = {
      id = "U6DSDQT-RHHKWPS-T5AI3LN-VVZSIAP-WOLWDDJ-GEC4JE6-LSL45CH-GGCXZQU";
      folders = [ "notes" ];
    };
  };

  selfFolders = if peers ? ${host} then peers.${host}.folders else [ ];

  addressesOf =
    name: p:
    if p ? addresses then
      p.addresses
    else if (inventory.machines.${name}.tailscale.ip4 or null) != null then
      [ "tcp://${inventory.machines.${name}.tailscale.ip4}:22000" ]
    else
      [ ];

  certSecret = "syncthing-${host}-cert";
  keySecret = "syncthing-${host}-key";
  certFile = ../secrets + "/${certSecret}.age";
  keyFile = ../secrets + "/${keySecret}.age";
  hasHostSecrets = isHost && builtins.pathExists certFile && builtins.pathExists keyFile;
in
{
  config = {
    services.syncthing = {
      enable = lib.mkDefault false;
      user = "turbio";
      group = "users";
      #openDefaultPorts = true; # todo(turbio): magic hostnames
      relay.enable = false;

      settings = {
        options = {
          urAccepted = -1;
          globalAnnounceEnabled = false;
          localAnnounceEnabled = false;
          natEnabled = false;
        };
        folders = lib.genAttrs allFolders (f: {
          enable = lib.mkDefault (builtins.elem f selfFolders);
          path = lib.mkDefault defaultPaths.${f};
          devices = builtins.filter (d: builtins.elem f peers.${d}.folders) (builtins.attrNames peers);
        });
        devices = lib.mapAttrs (
          name: p:
          {
            inherit (p) id;
          }
          // lib.optionalAttrs (p ? addresses || inventory.machines ? ${name}) {
            addresses = addressesOf name p;
          }
        ) peers;
      };
    }
    // lib.optionalAttrs isHost {
      dataDir = lib.mkDefault "/home/turbio";
      configDir = lib.mkDefault "/home/turbio/.config/syncthing";
      cert = lib.mkIf (cfg.enable && hasHostSecrets) (
        lib.mkDefault config.age.secrets.${certSecret}.path
      );
      key = lib.mkIf (cfg.enable && hasHostSecrets) (lib.mkDefault config.age.secrets.${keySecret}.path);
    };

    assertions = lib.optionals isHost [
      {
        assertion = !cfg.enable || (peers ? ${host});
        message = "syncthing: host '${host}' enables services.syncthing but is not listed in services/syncthing.nix `peers`";
      }
      {
        assertion = !cfg.enable || (cfg.cert != null && cfg.key != null);
        message = "syncthing: host '${host}' enables services.syncthing but secrets/${certSecret}.age and/or secrets/${keySecret}.age are missing (run `nix run .#syncthing-gen-key -- ${host}`)";
      }
    ];
  }
  // lib.optionalAttrs isHost {
    age.secrets = lib.mkIf (cfg.enable && hasHostSecrets) {
      ${certSecret}.file = certFile;
      ${keySecret}.file = keyFile;
    };
  };
}
