# darktable nightly for the spektrafilm module (not in 5.6.x)
# https://github.com/darktable-org/darktable/releases/tag/nightly
#
# fetching submodules one by one instead of fetchSubmodules so we skip
# src/tests/integration (~3.6GB of raw files)
{
  lib,
  darktable,
  fetchFromGitHub,
  opencv,
  libarchive,
}:
let
  version = "5.7.0+1224.gc6d8389bf6";
  rev = "c6d8389bf6afdfd26df437eeedb0323f054180c7";

  submodules = {
    "src/external/rawspeed" = fetchFromGitHub {
      owner = "darktable-org";
      repo = "rawspeed";
      rev = "c835b05aecfacb7343f7c424abd620aa12116c3f";
      hash = "sha256-eLoBcfrpqqUl62+hEP8HpqCQ6U3y0J3QgBGiOj9uLHY=";
    };
    "src/external/LibRaw" = fetchFromGitHub {
      owner = "LibRaw";
      repo = "LibRaw";
      rev = "f74ddd995c5447458f132a5377ca0f4b394dff6e";
      hash = "sha256-ofnSmZ4kmdGLB+na13jpx+S16ZfU4wUmSVhz4CghraM=";
    };
    "src/external/OpenCL" = fetchFromGitHub {
      owner = "KhronosGroup";
      repo = "OpenCL-Headers";
      rev = "8a97ebc88daa3495d6f57ec10bb515224400186f";
      hash = "sha256-XcDzBt4EAsip+5/lbZwPBO7/nDGAognUkJO/2Jg4OeY=";
    };
    "src/external/libxcf" = fetchFromGitHub {
      owner = "houz";
      repo = "libxcf";
      rev = "64efecf63ddd952ccf654e479714aaae6f8c5986";
      hash = "sha256-gKmuy7+ZG0NP6OHEPh+r8Z7il7ZeJN5vxZj5dEL5xaU=";
    };
    "src/external/whereami" = fetchFromGitHub {
      owner = "gpakosz";
      repo = "whereami";
      rev = "e07bc35ecd92ee4c3ac71cf0fb6b01132bfa50de";
      hash = "sha256-WkMWMFqkg/m+QUP1lCIMjYHrxX1JvUUnuitak3OmdwU=";
    };
    "src/external/lua-scripts" = fetchFromGitHub {
      owner = "darktable-org";
      repo = "lua-scripts";
      rev = "055ef31b09a4a67671aa51c4b2a5a5ea9d1317c7";
      hash = "sha256-Sd5+ik+Ux4s+5pTYmduhbB9+u4cLakAb2EqL1IThk4k=";
    };
  };

  copySubmodules = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (path: src: ''
      rmdir ${path}
      cp -r ${src} ${path}
      chmod -R u+w ${path}
    '') submodules
  );
in
darktable.overrideAttrs (old: {
  inherit version;

  src = fetchFromGitHub {
    owner = "darktable-org";
    repo = "darktable";
    inherit rev;
    hash = "sha256-VMH3NghaU1tOlBcZy4rUSJwV8iNRaE3haPhMUtpk3gY=";
  };

  # master turns on USE_OPENCV by default and needs libarchive for .dtdata sidecars
  buildInputs = old.buildInputs ++ [
    opencv
    libarchive
  ];

  postPatch = (old.postPatch or "") + ''
    ${copySubmodules}

    # no .git dir, so cmake expects src/version_gen.c like the release tarballs
    sh tools/create_version_c.sh src/version_gen.c "${version}"
  '';

  meta = old.meta // {
    changelog = "https://github.com/darktable-org/darktable/releases/tag/nightly";
  };
})
