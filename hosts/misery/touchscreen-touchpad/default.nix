{
  pkgs,
  lib,
  inventory,
  ...
}:
let
  touchscreen-touchpad = pkgs.callPackage ./touchscreen-touchpad.nix { };
  touchscreen-touchpad-panel = pkgs.callPackage ./touchscreen-touchpad-panel.nix { };
  touchscreen-touchpad-overlay = pkgs.callPackage ./touchscreen-touchpad-overlay.nix { };
in
{
  # for when another display's the one in use. toggled with Mod+P (wrappers.nix)
  systemd.user.services.touchscreen-touchpad = {
    description = "Touchscreen as a touchpad";
    partOf = [ "graphical-session.target" ];

    serviceConfig = {
      ExecStartPre = "${lib.getExe touchscreen-touchpad-panel} on eDP-1";
      # the panel's mounted 90 degrees counter-clockwise, 270 is laptop-side-up
      ExecStart = ''${touchscreen-touchpad}/bin/touchscreen-touchpad --device "${inventory.machines.misery.touchscreen}" --rotate 270'';
      ExecStopPost = "${lib.getExe touchscreen-touchpad-panel} off eDP-1";
      # the touchscreen can go away across a suspend
      Restart = "on-failure";
      RestartSec = 1;
    };
  };

  systemd.user.services.touchscreen-touchpad-overlay = {
    description = "Show a touchpad on the panel while it's a touchpad";
    bindsTo = [ "touchscreen-touchpad.service" ];
    after = [ "touchscreen-touchpad.service" ];
    wantedBy = [ "touchscreen-touchpad.service" ];

    serviceConfig = {
      ExecStart = "${lib.getExe touchscreen-touchpad-overlay} eDP-1";
      Restart = "on-failure";
      RestartSec = 1;
    };
  };

  systemd.user.services.touchscreen-touchpad-watch = {
    description = "Leave touchpad mode when the other display goes away";
    bindsTo = [ "touchscreen-touchpad.service" ];
    after = [ "touchscreen-touchpad.service" ];
    wantedBy = [ "touchscreen-touchpad.service" ];

    serviceConfig = {
      ExecStart = "${lib.getExe touchscreen-touchpad-panel} watch eDP-1";
      Restart = "on-failure";
      RestartSec = 1;
    };
  };
}
