{
  description = "dotfiles";

  nixConfig = {
    #abort-on-warn = true;
    extra-experimental-features = [ "pipe-operators" ];
    extra-substituters = [ "https://nixcache.turb.io" ];
    extra-trusted-public-keys = [ "nixcache.turb.io:FFCylJ0fphGs8IdYdpZBczLpUM9QRDzlN1oIUf2VxHI=" ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable-small";

    nix.url = "github:turbio/nix/master";
    # TODO(turbio): can't follow, unstable Boost breaks URL tests

    nixvim.url = "github:nix-community/nixvim/main";
    nixvim.inputs.nixpkgs.follows = "nixpkgs";

    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    github-copilot-vim = {
      flake = false;
      url = "github:github/copilot.vim";
    };
    muble-vim = {
      flake = false;
      url = "github:turbio/muble.vim";
    };
    lsp-lines-nvim = {
      flake = false;
      url = "git+https://git.sr.ht/~whynothugo/lsp_lines.nvim";
    };
    livewallpaper = {
      flake = false;
      url = "github:turbio/live_wallpaper/nixfix";
    };
    evaldb = {
      flake = false;
      url = "github:turbio/evaldb";
    };
    schemeclub = {
      flake = false;
      url = "github:turbio/schemeclub/nix";
    };
    flippyflops.url = "github:turbio/flippyflops?dir=dots.turb.io";
    # TODO(turbio): mkYarnPackage is gone from unstable, park flippyflops on 25.11 until its build is ported to the yarn hooks
    nixpkgs-flippyflops.url = "github:nixos/nixpkgs/nixos-25.11";
    flippyflops.inputs.nixpkgs.follows = "nixpkgs-flippyflops";
    wrappers.url = "github:lassulus/wrappers";
    wrappers.inputs.nixpkgs.follows = "nixpkgs";

    raspberry-pi-nix.url = "github:tstat/raspberry-pi-nix";
    raspberry-pi-nix.inputs.nixpkgs.follows = "nixpkgs";

    nixos-hardware.url = "github:NixOS/nixos-hardware";
    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";

    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs";

    terranix.url = "github:terranix/terranix";
    terranix.inputs.nixpkgs.follows = "nixpkgs";

    microvm.url = "github:microvm-nix/microvm.nix";
    microvm.inputs.nixpkgs.follows = "nixpkgs";

    buildbot-nix.url = "github:nix-community/buildbot-nix";
    buildbot-nix.inputs.nixpkgs.follows = "nixpkgs";

    llm-agents.url = "github:numtide/llm-agents.nix/main";

    lore = {
      # local checkout while iterating; switch to forge/github url once pushed
      url = "path:/home/turbio/src/lore";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      disko,
      nixvim,
      wrappers,
      agenix,
      nix-index-database,
      ...
    }@inputs:
    let
      lib = nixpkgs.lib;

      # inventory.nix is data only; lib/inventory.nix derives the addresses,
      # checks and helpers from it
      inventory = import ./lib/inventory.nix;

      # local copy of git+https://git.turb.io/vmshell while both sides are
      # being iterated on together; push it back upstream once it settles
      vmshell = import ./vmshell {
        inherit nixpkgs;
        microvm = inputs.microvm;
      };

      # args pass through to wrappers.nix, e.g. a per-host font
      mkWrappersOverlay =
        args: final: prev:
        import ./wrappers.nix (
          {
            inherit lib;
            pkgs = final;
          }
          // args
        )
        |> (nixpkgs.lib.mapAttrs' (
          name: config:
          # keep pkgs.zsh stock. kitty and direnv run zsh in their tests and
          # choke on our zshrc, and we lose the cache hit
          nixpkgs.lib.nameValuePair (if name == "zsh" then "zsh-wrapped" else name) (
            wrappers.wrapperModules.${name}.apply {
              config = {
                pkgs = prev;
              }
              // config;
            }
            |> (a: a.wrapper)
          )
        ));

      wrappersOverlay = mkWrappersOverlay { };

      secretsModuleFor =
        hostname:
        (inventory.machines.${hostname}.secrets or [ ])
        |> lib.map (s: {
          age.secrets.${s}.file = ./secrets/${s}.age;
        });

      hostModulesList =
        extraModules: hostname:
        [
          nix-index-database.nixosModules.default
          agenix.nixosModules.default
          #./modules/wg-vpn.nix
          ./modules/vm-host.nix
          ./modules/vm-routes.nix
          ./modules/int-dns.nix
          ./configuration.nix
          ./services/syncthing.nix
          (./hosts + "/${hostname}" + /configuration.nix)
          (./hosts + "/${hostname}" + /hardware-configuration.nix)
          #./vpn.nix
          disko.nixosModules.disko
          {
            nixpkgs.overlays = [
              # ahead of the wrappers, which wrap whatever noctalia they're handed
              (final: prev: {
                noctalia = import ./packages/noctalia-capsule-blur.nix { inherit (prev) noctalia; };
              })
              (mkWrappersOverlay { machine = inventory.machines.${hostname}; })
              #inputs.nix.overlays.default
              (final: prev: {
                flippyflops = inputs.flippyflops.packages.${inventory.machines.${hostname}.arch}.flippyflops;
              })
            ];

            nix.package =
              let
                arch = inventory.machines.${hostname}.arch;
              in
              # the fork isn't cached for arm and its seccomp test gate
              # (enosys) can't run under binfmt, so cross it from x86 instead
              if arch == "aarch64-linux" then
                (inputs.nix.lib.makeComponents {
                  pkgs = inputs.nix.inputs.nixpkgs.legacyPackages.x86_64-linux.pkgsCross.aarch64-multiplatform;
                }).nix-everything
              else
                inputs.nix.packages.${arch}.nix;
          }
        ]
        # the workstation half: nixvim alone drags ghc and clang along, the
        # edges can't afford it
        ++ lib.optionals (!(inventory.machines.${hostname}.minimal or false)) [
          ./desktop.nix
          ./home.nix
          ./vim.nix
          nixvim.nixosModules.nixvim
        ]
        ++ (secretsModuleFor hostname)
        ++ extraModules;

      hostSpecialArgs = hostname: {
        inherit hostname;
        assignments = import ./assignments.nix;
        inherit inventory;
        microvm = inputs.microvm;
        repos = inputs;
      };

      mksystem =
        extraModules: hostname:
        nixpkgs.lib.nixosSystem {
          system = inventory.machines.${hostname}.arch;
          modules = hostModulesList extraModules hostname;
          specialArgs = hostSpecialArgs hostname;
        };

      # `nix run .#appliance`
      appliances = import ./appliances {
        pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
        inherit (inputs) terranix;
      };

      mapEachHost =
        fn:
        builtins.readDir ./hosts
        |> builtins.attrNames
        # hosts/vm is an empty placeholder; the bare nixosConfiguration
        # would fail eval for lack of a root fs, so skip it here.
        |> builtins.filter (c: c != "vm")
        |> map (c: {
          name = c;
          value = fn c;
        })
        |> builtins.listToAttrs;
    in
    {
      overlays.default = wrappersOverlay;

      nixosConfigurations = (mapEachHost <| mksystem [ ]) // {
        joast = mksystem [ { _module.args.netbootImages = self.netbootImages; } ] "joast";
      };

      nixosModules.wg-vpn = import ./modules/wg-vpn.nix;

      apps.x86_64-linux = {
        appliance = appliances.app;
        syncthing-gen-key =
          let
            pkgs = nixpkgs.legacyPackages.x86_64-linux;
            script = pkgs.writeShellApplication {
              name = "syncthing-gen-key";
              runtimeInputs = [
                pkgs.age
                pkgs.syncthing
              ];
              text = ''
                set -euo pipefail
                host="''${1:-}"
                if [ -z "$host" ]; then
                  echo "usage: nix run .#syncthing-gen-key -- <hostname>" >&2
                  exit 1
                fi
                if [ ! -f secrets/secrets.nix ]; then
                  echo "run from the repository root (secrets/secrets.nix not found)" >&2
                  exit 1
                fi

                cert_secret="syncthing-''${host}-cert.age"
                key_secret="syncthing-''${host}-key.age"

                if [ -e "secrets/$cert_secret" ] || [ -e "secrets/$key_secret" ]; then
                  echo "refusing to overwrite existing secrets/''${cert_secret} or secrets/''${key_secret}" >&2
                  exit 1
                fi

                read_keys() {
                  nix eval --impure --raw --expr \
                    "builtins.concatStringsSep \"\n\" (import ./secrets/secrets.nix).\"$1\".publicKeys"
                }

                mapfile -t cert_keys < <(read_keys "$cert_secret")
                mapfile -t key_keys < <(read_keys "$key_secret")

                tmp=$(mktemp -d)
                chmod 700 "$tmp"
                trap 'rm -rf "$tmp"' EXIT

                syncthing generate --home "$tmp" --no-port-probing >/dev/null
                device_id=$(syncthing device-id --home "$tmp")

                encrypt() {
                  local out="$1" src="$2"
                  shift 2
                  local args=()
                  for k in "$@"; do
                    args+=(-r "$k")
                  done
                  age "''${args[@]}" -o "$out" "$src"
                }

                encrypt "secrets/$cert_secret" "$tmp/cert.pem" "''${cert_keys[@]}"
                encrypt "secrets/$key_secret" "$tmp/key.pem" "''${key_keys[@]}"

                echo "wrote secrets/$cert_secret and secrets/$key_secret"
                echo ""
                echo "add to peers in services/syncthing.nix:"
                echo "  ''${host} = {"
                echo "    id = \"''${device_id}\";"
                echo "    folders = allFolders;"
                echo "  };"
              '';
            };
          in
          {
            type = "app";
            program = "${script}/bin/syncthing-gen-key";
          };
      };

      netbootableConfigurations = mapEachHost <| mksystem [ ./modules/netbootable_scratch.nix ];

      netbootableSystems = mapEachHost (
        h: self.netbootableConfigurations.${h}.config.system.build.netbootSystem
      );

      # nix run 'github:nix-community/disko/latest#disko-install' -- --write-efi-boot-entries --flake '.#<host>' --disk main /dev/<disk>
      packages.x86_64-linux = {
        # plain upstream minimal installer iso, same as the one off the
        # download page. nix build .#installer-iso, writes to result/iso/
        installer-iso =
          (nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            modules = [
              "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
              (
                { lib, pkgs, ... }:
                {
                  nix.settings.experimental-features = [
                    "nix-command"
                    "flakes"
                    "pipe-operators"
                  ];

                  # ssh in as nixos:nixos. the profile leaves the account
                  # passwordless and sshd won't take an empty password
                  users.users.nixos.initialHashedPassword = lib.mkForce null;
                  users.users.nixos.initialPassword = "nixos";
                  services.openssh.settings.PasswordAuthentication = true;

                  # dump the addr + how to get in on the console once dhcp lands,
                  # headless boxes otherwise give you nothing to ssh to
                  systemd.services.ssh-banner = {
                    wantedBy = [ "multi-user.target" ];
                    after = [ "network-online.target" ];
                    wants = [ "network-online.target" ];
                    path = with pkgs; [
                      iproute2
                      gnugrep
                    ];
                    serviceConfig = {
                      Type = "oneshot";
                      RemainAfterExit = true;
                    };
                    script = ''
                      ip=$(ip -4 -o addr show scope global | grep -oE 'inet [0-9.]+' | cut -d' ' -f2 | head -1)
                      {
                        echo
                        echo "  ip: ''${ip:-<no ipv4 yet>}"
                        echo "  ssh nixos@''${ip:-<ip>}  (password: nixos)"
                        echo
                      } > /dev/tty1
                    '';
                  };
                }
              )
            ];
          }).config.system.build.isoImage;
      }
      // (wrappersOverlay nixpkgs.legacyPackages.x86_64-linux nixpkgs.legacyPackages.x86_64-linux)
      // appliances.packages
      // {
        vim =
          let
            pkgs = import nixpkgs {
              system = "x86_64-linux";
              config.allowUnfree = true;
            };
          in
          nixvim.legacyPackages.x86_64-linux.makeNixvimWithModule {
            inherit pkgs;
            module = import ./vimconfig.nix {
              inherit pkgs;
              repos = inputs;
              isDesktop = false;
            };
          };

        devtools =
          let
            system = "x86_64-linux";
            pkgs = import nixpkgs { inherit system; };
          in
          pkgs.buildEnv {
            name = "tools-for-deving";
            paths =
              let
                mypkgs = self.packages.x86_64-linux;
              in
              [
                mypkgs.zsh-wrapped
                mypkgs.vim
                mypkgs.tmux

                inputs.agenix.packages.${system}.agenix

                # omitted, they update too often
                inputs.llm-agents.packages.${system}.codex
                inputs.llm-agents.packages.${system}.claude-code

              ]
              ++ (with pkgs; [
                appimage-run
                arduino
                binwalk
                btop
                bubblewrap
                clang
                cloc
                coreutils-full
                deploy-rs
                dfc
                difftastic
                dnsutils
                entr
                fakeroot
                fakeroot
                fish
                (pkgs.lib.setPrio 1 gcc) # prefer gcc for overlap w clang
                gdb
                git
                gnumake
                gnupg
                go
                htop
                iotop
                iperf
                iptables
                jq
                killall
                lsof
                ncdu
                nethogs
                nftables
                nixd
                nixos-firewall-tool
                nixpkgs-fmt
                nix-tree
                nmap
                nodejs
                perf
                progress
                pv
                python3
                rust-analyzer
                shellcheck
                silver-searcher-ng
                wget
                wget2
                nix-diff
              ]);
          };
      };

      netbootImages =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          allHosts = builtins.attrNames self.netbootableConfigurations;
          pairs = builtins.concatMap (
            hostname:
            let
              cfg = self.netbootableConfigurations.${hostname};
              macs = cfg.config.netboot.macAddresses;
              system = self.netbootableSystems.${hostname};
            in
            map (mac: {
              name = mac;
              path = system;
            }) macs
          ) allHosts;
        in
        pkgs.linkFarm "netboot-images" pairs;

      # ci (buildbot) builds the checks tree. host toplevels are the real
      # signal: each embeds the host's full closure, and the hypervisors'
      # toplevels embed every vm they place — so "joast builds" covers the
      # whole vm fleet. split by arch so each attr lands on a worker that
      # can actually build it.
      checks =
        let
          toplevels = lib.mapAttrs' (
            name: cfg: lib.nameValuePair "host-${name}" cfg.config.system.build.toplevel
          );
          hostsBy =
            system:
            lib.filterAttrs (name: _: inventory.machines.${name}.arch == system) self.nixosConfigurations;
        in
        {
          x86_64-linux = toplevels (hostsBy "x86_64-linux") // {
            joast-boot = import ./tests/joast-boot.nix {
              pkgs = nixpkgs.legacyPackages.x86_64-linux;
              joast = self.nixosConfigurations.joast;
            };
            joast-vms = import ./tests/joast-boot.nix {
              pkgs = nixpkgs.legacyPackages.x86_64-linux;
              joast = self.nixosConfigurations.joast;
              withVms = true;
            };
          };
          aarch64-linux = toplevels (hostsBy "aarch64-linux");
        };

      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-rfc-style;
    };
}
