# ./touchscreen-touchpad, with python-evdev baked in
{
  writers,
  python3Packages,
}:
writers.writePython3Bin "touchscreen-touchpad" {
  libraries = [ python3Packages.evdev ];
  doCheck = false;
} (builtins.readFile ./touchscreen-touchpad)
