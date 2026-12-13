{ pkgs, ... }:
rec {
  extra = with pkgs; [
    obs-studio-plugins.wlrobs
    obs-studio
    zoom-us
    chromium
    aseprite
    cubicsdr
    (callPackage ./packages/darktable-nightly.nix { })

    #saleae-logic-2
    qemu

    clang
    gcc
    go
    rust-analyzer

    vagrant
    steam

    openscad
    mars-mips

    wineWowPackages.staging

    prusa-slicer
    orca-slicer

    element-desktop
    discord

    arduino

    inkscape

    wf-recorder

    spotify

    obsidian
  ];

  desktop =
    with pkgs;
    [
      urbit

      _1password-gui
      _1password-cli

      uhubctl
      fwupd

      nix-output-monitor

      nixpkgs-fmt
      neovide
      pavucontrol
      pass
      gsettings-desktop-schemas
      lsb-release

      arc-theme

      # wayland
      wdisplays
      flashfocus
      xdg-utils
      dconf-editor
      swaylock
      syncthingtray

      # need pactl for sway stuff
      pulseaudio

      # waybar stuff
      playerctl
      libappindicator

      polkit
      polkit_gnome

      # gdbus
      glib

      docker-compose

      nautilus
      file-roller

      linuxPackages.v4l2loopback
      gimp

      niri
      ghostty
      alacritty

      slurp
      grim
      wl-clipboard

      eog
      mpv

      wev

      ocl-icd

      ffmpeg
      gnome-power-manager
      gparted
      gnupg
      imagemagick
      lan-mouse
      logisim
    ]
    ++ extra;

  # the bar, notifications, launcher and applets. hosts on noctalia skip
  # these, it does all of it itself
  shell = with pkgs; [
    waybar
    waybar-mpris
    mako
    fuzzel

    # network manager tray
    networkmanagerapplet
    blueman
  ];

  core = with pkgs; [
    wget
    git
    htop
    btop
    busybox
    fish
    silver-searcher-ng
    pv

    gnumake
    gdb

    jq

    cloc

    ncdu
    dfc

    bind.dnsutils
    perf
    iptables
    nftables

    entr

    man-pages
    man-pages-posix

    tmux
    wireguard-tools

    iperf
    iotop
    nethogs
    nmap
    progress
    nixos-firewall-tool

    shellcheck
  ];
}
