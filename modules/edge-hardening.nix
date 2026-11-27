{ lib, ... }:
{
  # configuration.nix turns on nfs for everyone, edges don't mount anything
  # and it drags in rpcbind on :111 + sunrpc
  boot.supportedFilesystems.nfs = lib.mkForce false;

  # edges never build, closures get copied in from joast. so no sandbox
  # either, which lets us drop user namespaces entirely
  nix.settings = {
    max-jobs = 0;
    sandbox = false;
    allowed-users = [
      "root"
      "@wheel"
    ];
  };
  security.allowUserNamespaces = false;
}
