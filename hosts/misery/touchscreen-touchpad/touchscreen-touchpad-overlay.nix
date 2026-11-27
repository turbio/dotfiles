# ./touchscreen-touchpad-overlay, wrapped so it can find gtk's typelibs
{
  python3Packages,
  gobject-introspection,
  gtk4,
  gtk4-layer-shell,
  wrapGAppsHook4,
}:
python3Packages.buildPythonApplication {
  pname = "touchscreen-touchpad-overlay";
  version = "0";
  pyproject = false;

  dontUnpack = true;

  nativeBuildInputs = [
    gobject-introspection
    wrapGAppsHook4
  ];

  buildInputs = [
    gtk4
    gtk4-layer-shell
  ];

  dependencies = [ python3Packages.pygobject3 ];

  # it has to load before libwayland, or gtk makes a regular window instead
  preFixup = ''
    gappsWrapperArgs+=(--prefix LD_PRELOAD : ${gtk4-layer-shell}/lib/libgtk4-layer-shell.so)
  '';

  installPhase = ''
    install -Dm755 ${./touchscreen-touchpad-overlay} $out/bin/touchscreen-touchpad-overlay
  '';

  meta.mainProgram = "touchscreen-touchpad-overlay";
}
