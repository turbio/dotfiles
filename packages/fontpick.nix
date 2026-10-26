# bin/fontpick, with fzf and fontconfig baked in. alacritty itself comes from
# PATH so `alacritty msg` talks to whichever one the window is running
{
  lib,
  writeShellApplication,
  coreutils,
  gnugrep,
  gnused,
  fontconfig,
  fzf,
}:
writeShellApplication {
  name = "fontpick";

  runtimeInputs = [
    coreutils # mktemp, cut, sort, tr, cat, wc
    gnugrep
    gnused # undo
    fontconfig # fc-list
    fzf
  ];

  # the shebang would land mid-file once writeShellApplication adds its own
  text = lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ../bin/fontpick);

  meta.mainProgram = "fontpick";
}
