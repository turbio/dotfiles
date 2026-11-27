# ./touchscreen-touchpad-panel, with its runtime deps baked in
{
  lib,
  writeShellApplication,
  brightnessctl,
  coreutils,
  jq,
  niri,
  systemd,
}:
writeShellApplication {
  name = "touchscreen-touchpad-panel";

  runtimeInputs = [
    brightnessctl
    coreutils # touch, rm, sleep
    jq
    niri # niri msg
    systemd # udevadm, systemctl
  ];

  # the shebang would land mid-file once writeShellApplication adds its own
  text = lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./touchscreen-touchpad-panel);

  meta.mainProgram = "touchscreen-touchpad-panel";
}
