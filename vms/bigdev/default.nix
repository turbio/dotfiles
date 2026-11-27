{ lib, pkgs, ... }:
let
  bigdevKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKgLEls1igehuR4NNp4Yoh8k2kO+bO9rCoZDkLuE8qiB turbio@bigdev";
in
{
  microvm.balloon = true;

  # root is persistent so the overlay can just sit on it
  microvm.writableStoreOverlay = "/nix/.rw-store";

  services.fstrim.enable = true;

  nix.enable = lib.mkForce true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
    "pipe-operators"
  ];
  nix.settings.trusted-users = [ "turbio" ];

  nix.settings.substituters = [
    "https://nixcache.int.turb.io"
    "https://nix-community.cachix.org"
    "https://cache.nixos.org/"
  ];
  nix.settings.trusted-public-keys = [
    "nixcache.turb.io:FFCylJ0fphGs8IdYdpZBczLpUM9QRDzlN1oIUf2VxHI="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
  ];

  environment.systemPackages = [ pkgs.git ];

  users.users.turbio = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      bigdevKey
    ];
  };
  users.users.tessa = {
    openssh.authorizedKeys.keys = [
      bigdevKey
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDfkmxpq7g3IOrhX7m7QpPpyKYGI8R2a/SjAxZAMbh9YsHnWmdbGwy3ak6Vs44Z84xMmll+tHv/tafIedO65B3SHjzaRNwhUcHB4r4ydOXn9aiOMexrNQaUB85rfQ2LEdcocyf6DpgKlJfEqKXFZdNcnZ+iWWWubMHsbVuhN+X2nhNZOCVizRIJtKMIjnA9iPbNxHTKdr6vU6CwwRqm+5NXKtsAXE6rwWpAGI9zeJGaDyt6iQuJ2IM2BMfpmfckOsuiamvBdoi25Xs6h3wyJtwtxiq50pg5QFCxnhECh03COlMid6fHkNS49C+qbwqrspiJPV71wxVZKVo7XGHpSLpd tessa"
    ];
    isNormalUser = true;
  };
  security.sudo.wheelNeedsPassword = false;

  # dev.turb.io, the ccr hands wan :80/:443 to us. the nix side only does tls
  # and the include dirs, server blocks and locations get edited in the vm:
  #   /etc/nginx/conf.d/*.conf      http level, new server blocks
  #   /etc/nginx/default.d/*.conf   inside the dev.turb.io server
  #   /srv/www                      the docroot
  # then `sudo nginx -t -c /etc/nginx/nginx.conf && sudo systemctl reload nginx`
  security.acme.acceptTerms = true;
  security.acme.defaults.email = "acme@turb.io";
  services.nginx = {
    enable = true;
    # runs off /etc/nginx/nginx.conf instead of the store path so -t works
    enableReload = true;
    appendHttpConfig = "include /etc/nginx/conf.d/*.conf;";
    virtualHosts."dev.turb.io" = {
      default = true;
      enableACME = true;
      forceSSL = true;
      root = "/srv/www";
      extraConfig = "include /etc/nginx/default.d/*.conf;";
    };
  };
  systemd.tmpfiles.rules = [
    "d /etc/nginx/conf.d 2775 root wheel -"
    "d /etc/nginx/default.d 2775 root wheel -"
    "d /srv/www 2775 root wheel -"
    "C /srv/www/index.html 0664 root wheel - ${pkgs.writeText "index.html" "hi from bigdev\n"}"
  ];
}
