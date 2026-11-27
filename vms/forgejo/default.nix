{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.forgejo;
  api = "http://127.0.0.1:${toString cfg.settings.server.HTTP_PORT}/api/v1";

  # accounts live here, not in the web ui. forgejo-accounts below makes the
  # running instance match on every boot: creates missing users, adds missing
  # keys and removes keys that aren't listed. a key added thru the ui is gone
  # on the next boot
  accounts = {
    turbio = {
      email = "turbio@turb.io";
      admin = true;
      keys = {
        turbio = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONmQgB3t8sb7r+LJ/HeaAY9Nz2aPS1XszXTub8A1y4n turbio";
        # the vm's own ~/.ssh/id_ed25519, same one vms/bigbuild trusts
        bigdev = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIfA+07mVgm3MASqLTuZJDH7IJzn2cp7upRAcyrP+8hr turbio@bigdev";
      };
    };
  };

  keyFile =
    name: keys:
    pkgs.writeText "forgejo-keys-${name}" (
      lib.concatStrings (lib.mapAttrsToList (title: key: "${title}\t${key}\n") keys)
    );

  createUser = name: a: ''
    if ! forgejo admin user list | awk 'NR > 1 { print $2 }' | grep -qx ${name}; then
      echo "creating ${name}"
      forgejo admin user create --username ${name} --email ${a.email} \
        ${lib.optionalString a.admin "--admin"} --random-password --must-change-password=false
    fi
  '';
in
{
  services.forgejo = {
    enable = true;

    database = {
      type = "sqlite3";
      path = "${cfg.stateDir}/forgejo.db";
    };

    settings = {
      DEFAULT.APP_NAME = "forge";

      server = {
        DOMAIN = "forge.turb.io";
        ROOT_URL = "https://forge.turb.io/";
        HTTP_ADDR = "0.0.0.0";
        HTTP_PORT = 3300;
        # tailnet/lan only, clone urls point straight at the vm
        SSH_DOMAIN = "forgejo.int.turb.io";
        SSH_PORT = 2222;
        SSH_LISTEN_PORT = 2222;
        START_SSH_SERVER = true;
        SSH_USER = "git";
        BUILTIN_SSH_SERVER_USER = "git";
        SSH_SERVER_KEY_EXCHANGES = lib.concatStringsSep "," [
          "mlkem768x25519-sha256"
          "sntrup761x25519-sha512@openssh.com"
          "curve25519-sha256"
          "curve25519-sha256@libssh.org"
          "ecdh-sha2-nistp256"
          "ecdh-sha2-nistp384"
          "ecdh-sha2-nistp521"
          "diffie-hellman-group14-sha256"
        ];
      };

      service.DISABLE_REGISTRATION = true;
      session.COOKIE_SECURE = true;
      actions.ENABLED = false;

      "git.config" = {
        "repack.writeBitmaps" = true;
      };

      "git.timeout".GC = 3600;

      "cron.git_gc_repos" = {
        ENABLED = true;
        RUN_AT_START = false;
        SCHEDULE = "@every 24h";
      };
    };
  };

  systemd.services.forgejo-accounts = {
    description = "Sync forgejo accounts and ssh keys from nix";
    wantedBy = [ "multi-user.target" ];
    after = [ "forgejo.service" ];
    requires = [ "forgejo.service" ];
    # the cli needs forgejo's own env (work dir, secret files) to open the db
    environment = removeAttrs config.systemd.services.forgejo.environment [ "PATH" ];
    path = [
      cfg.package
      pkgs.curl
      pkgs.jq
      pkgs.gawk
    ];
    serviceConfig = {
      Type = "oneshot";
      inherit (config.systemd.services.forgejo.serviceConfig)
        User
        Group
        LoadCredential
        WorkingDirectory
        ;
    };
    script = ''
      set -eu
      tokfile=${cfg.stateDir}/nix-token

      for _ in $(seq 30); do
        curl -fsS ${api}/version > /dev/null && break
        sleep 1
      done

      ${lib.concatStrings (lib.mapAttrsToList createUser accounts)}

      # key edits go thru the api as turbio, with a token minted once and kept
      # next to the db. if the file goes missing, delete the "nix" token in the
      # ui and reboot (the cli won't hand out a second one by that name)
      if [ ! -s "$tokfile" ]; then
        (umask 077; forgejo admin user generate-access-token --username turbio \
          --token-name nix --scopes write:admin,write:user --raw > "$tokfile")
      fi
      token=$(cat "$tokfile")
      auth="Authorization: token $token"

      sync_keys() {
        u=$1 want=$2
        have=$(curl -fsS -H "$auth" "${api}/users/$u/keys?limit=100")
        # forgejo keeps "type blob" and drops the comment, so compare on that
        while IFS=$'\t' read -r title key; do
          k=$(echo "$key" | cut -d' ' -f1,2)
          if ! jq -e --arg k "$k" 'any(.[]; (.key | split(" ") | .[:2] | join(" ")) == $k)' \
              <<< "$have" > /dev/null; then
            echo "adding key $title to $u"
            jq -n --arg t "$title" --arg k "$key" '{ title: $t, key: $k }' \
              | curl -fsS -H "$auth" -H 'content-type: application/json' \
                  -d @- "${api}/admin/users/$u/keys" > /dev/null
          fi
        done < "$want"
        jq -r '.[] | "\(.id)\t\(.key)"' <<< "$have" | while IFS=$'\t' read -r id key; do
          k=$(echo "$key" | cut -d' ' -f1,2)
          if ! cut -f2 "$want" | cut -d' ' -f1,2 | grep -qxF "$k"; then
            echo "removing key $id ($k) from $u"
            curl -fsS -X DELETE -H "$auth" "${api}/admin/users/$u/keys/$id"
          fi
        done
      }

      ${lib.concatStrings (
        lib.mapAttrsToList (name: a: "sync_keys ${name} ${keyFile name a.keys}\n") accounts
      )}
    '';
  };
}
