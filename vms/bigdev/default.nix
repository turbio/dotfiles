{
  lib,
  pkgs,
  repos,
  vm,
  ...
}:
let
  bigdevKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKgLEls1igehuR4NNp4Yoh8k2kO+bO9rCoZDkLuE8qiB turbio@bigdev";
  # same one configuration.nix hands every host
  meKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONmQgB3t8sb7r+LJ/HeaAY9Nz2aPS1XszXTub8A1y4n turbio";
  # ForceCommand swallows the command for scp/`ssh host cmd` too, so hand
  # those through and only attach when someone's actually at a terminal
  tmuxLogin = pkgs.writeShellScript "tmux-login" ''
    if [ -n "''${SSH_ORIGINAL_COMMAND:-}" ]; then
      exec "$SHELL" -lc "$SSH_ORIGINAL_COMMAND"
    elif [ -t 0 ]; then
      exec ${pkgs.tmux}/bin/tmux new-session -A -s main
    else
      exec "$SHELL" -l
    fi
  '';
in
{
  microvm.balloon = true;

  # inodeFileHandles = "never" costs virtiofsd an fd per inode the guest has
  # cached and w/ 200G the guest p much never forgets em. microvm's 1M ran
  # out and the store went ENFILE. later flag wins over microvm's
  microvm.virtiofsd.extraArgs = [ "--rlimit-nofile 8388608" ];

  # damon pages out file cache nobody's touched in 10min whenever free drops
  # under 40% (default wmarks), free page reporting hands it back to joast.
  # no swap in here so anon is pointless to try
  # https://docs.kernel.org/admin-guide/mm/damon/reclaim.html
  boot.kernelParams = [
    "damon_reclaim.skip_anon=Y"
    # us
    "damon_reclaim.min_age=600000000"
    "damon_reclaim.enabled=Y"
  ];

  # root is persistent so the overlay can just sit on it
  microvm.writableStoreOverlay = "/nix/.rw-store";

  services.fstrim.enable = true;

  # login is by hand like the hosts, state lives on the persistent root
  services.tailscale.enable = true;
  # tailnet clients come in thru joast's subnet route with their 100.x/fd7a
  # src. tailscale wants to drop those off non-tailscale0 ifaces and send the
  # replies out its own tunnel, where they die. keep replies from the lan
  # addrs on the main table and let the nixos firewall do the filtering
  services.tailscale.extraSetFlags = [ "--netfilter-mode=off" ];
  systemd.network.networks."10-lan".routingPolicyRules =
    map
      (from: {
        From = from;
        Table = "main";
        # ahead of tailscale's 5270
        Priority = 5200;
      })
      [
        vm.addr.ip4
        vm.addr.ip6
      ];

  nix.enable = lib.mkForce true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
    "pipe-operators"
  ];
  nix.settings.trusted-users = [
    "turbio"
    "datstrudel"
  ];

  # same cache both ways, the lan name is the fast one. the public name is
  # here too so flakes that ask for it (ours does) get it as any user
  nix.settings.substituters = [
    "https://nixcache.int.turb.io"
    "https://nixcache.turb.io"
    "https://nix-community.cachix.org"
    "https://cache.nixos.org/"
  ];
  nix.settings.trusted-public-keys = [
    "nixcache.turb.io:FFCylJ0fphGs8IdYdpZBczLpUM9QRDzlN1oIUf2VxHI="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
  ];

  environment.systemPackages = [ pkgs.git ];

  # guests don't get the host overlays, grab zsh-wrapped from our own flake
  nixpkgs.overlays = [ repos.self.overlays.default ];
  programs.zsh = {
    enable = true;
    package = pkgs.zsh-wrapped;
    # same deal as configuration.nix, the wrapper owns compinit and the prompt
    enableGlobalCompInit = false;
    promptInit = "";
  };

  users.users.turbio = {
    isNormalUser = true;
    shell = pkgs.zsh-wrapped;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      bigdevKey
      meKey
    ];
  };
  users.users.mason = {
    isNormalUser = true;
    shell = pkgs.zsh-wrapped;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      bigdevKey
      meKey
    ];
  };
  users.users.datstrudel = {
    openssh.authorizedKeys.keys = [
      bigdevKey
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDfkmxpq7g3IOrhX7m7QpPpyKYGI8R2a/SjAxZAMbh9YsHnWmdbGwy3ak6Vs44Z84xMmll+tHv/tafIedO65B3SHjzaRNwhUcHB4r4ydOXn9aiOMexrNQaUB85rfQ2LEdcocyf6DpgKlJfEqKXFZdNcnZ+iWWWubMHsbVuhN+X2nhNZOCVizRIJtKMIjnA9iPbNxHTKdr6vU6CwwRqm+5NXKtsAXE6rwWpAGI9zeJGaDyt6iQuJ2IM2BMfpmfckOsuiamvBdoi25Xs6h3wyJtwtxiq50pg5QFCxnhECh03COlMid6fHkNS49C+qbwqrspiJPV71wxVZKVo7XGHpSLpd tessa"
    ];
    isNormalUser = true;
    shell = pkgs.zsh-wrapped;
    extraGroups = [ "wheel" ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh.extraConfig = ''
    Match User datstrudel
      ForceCommand ${tmuxLogin}
  '';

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
