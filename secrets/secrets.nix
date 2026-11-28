let
  me = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIONmQgB3t8sb7r+LJ/HeaAY9Nz2aPS1XszXTub8A1y4n";
  aackle = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPKa5CiDUyWLbYaB/h0r7fSTd3dRS/1OImKvR8B109+/";
  backle = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFPCXE7qQxOFsDTxN0/LLExtNr2oRYxnMvJyW7UddWhO";
  cackle = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM5hSwGfL0Ff+jvnpfPdEQA6uuFCNF0NpBbsCW4i8Qgp";
  ballos = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJWYDyDSh9zG0qFoJHMOM0W4QnXPsPZ7Z2D/QkdOQYIq";
  curly = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINLLasBaQX/IdGPbnrD5TyPKHOBwaSnZNC9irMv16Bi1";
  itoh = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMRyt+V0ZWL+ISnC7J/d07Sj8k8/yZn2pkFCDC16XTvA";
  misery = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdQCnd7N52epqbs9nP36nH3zLi1JBJe3bcGhSjUWRO0";
  joast = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBOJ/J+mKaSFqz6HwYJv0jNhfNRGKdWydZaCDfW5iAdK";
  all = [
    me
    aackle
    backle
    cackle
    ballos
    joast
    curly
    itoh
    misery
  ];
in
{
  "userpassword.age".publicKeys = all;

  # generate with `tsig-keygen rfc2136key`
  "rfc2136-acme.age".publicKeys = all;
  "rfc2136-xfer.age".publicKeys = all;

  "forgejo-oauth-secret.age".publicKeys = all;
  "forgejo-webhook-secret.age".publicKeys = all;
  "forgejo-admin-password.age".publicKeys = all;

  # buildbot forgejo api token
  "forgejo-api-token.age".publicKeys = all;

  "ipinfo-token.age".publicKeys = all;

  # shared read-only routeros api password for the mikrotik exporter
  # (vms/mikrotikexp)
  "mikrotik-exporter-password.age".publicKeys = [
    me
    joast
  ];
  "nix-builders-ssh-key.age".publicKeys = all;

  "syncthing-cert.age".publicKeys = all;
  "syncthing-key.age".publicKeys = all;
  "syncthing-gui-password.age".publicKeys = all;

  # per-host syncthing keys (`nix run .#syncthing-gen-key -- <host>`)
  "syncthing-curly-cert.age".publicKeys = [
    me
    curly
  ];
  "syncthing-curly-key.age".publicKeys = [
    me
    curly
  ];
  "syncthing-itoh-cert.age".publicKeys = [
    me
    itoh
  ];
  "syncthing-itoh-key.age".publicKeys = [
    me
    itoh
  ];
  "syncthing-misery-cert.age".publicKeys = [
    me
    misery
  ];
  "syncthing-misery-key.age".publicKeys = [
    me
    misery
  ];
  "nixcache-key.age".publicKeys = all;

  "radicle-key.age".publicKeys = all;

  "gcp-backups-service-account.age".publicKeys = [
    me
    joast
  ];

  # hmac key for the s3/xml api (multipart upload); two lines, access id
  # then secret. `gcloud storage hmac create backups@personal-214003...`
  "gcp-backups-hmac.age".publicKeys = [
    me
    joast
  ];
}
