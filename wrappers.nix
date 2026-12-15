{
  pkgs,
  lib,
  # the host's inventory entry, for per-host tweaks:
  #   font: replaces terminus in the terminals, launcher, bar and notifications
  #   gaps: niri's gaps between windows
  #   rounding: niri's window corner radius
  #   touchscreen: input device name, adds niri's touchpad mode toggle
  #   compactBar: half height waybar
  #   noctalia: noctalia as the bar, notifications and launcher, in place of
  #     waybar, mako and fuzzel
  #   naturalMouseScroll: reverse mouse scroll direction in niri
  machine ? { },
  ...
}:
let
  font = machine.font or null;
  gaps = machine.gaps or 10;
  rounding = machine.rounding or 6;
  compactBar = machine.compactBar or false;
  noctalia = machine.noctalia or false;
  naturalMouseScroll = machine.naturalMouseScroll or false;
  # what draws the bar and notifications
  shell =
    if noctalia then
      [ pkgs.noctalia ]
    else
      [
        pkgs.waybar
        pkgs.mako
      ];
  # the launcher and its dmenu mode, as niri spawn arguments
  launcher =
    if noctalia then
      ''"${lib.getExe pkgs.noctalia}" "msg" "panel-toggle" "launcher"''
    else
      ''"${lib.getExe pkgs.fuzzel}"'';
  dmenu =
    if noctalia then
      ''"${lib.getExe pkgs.noctalia}" "dmenu"''
    else
      ''"${lib.getExe pkgs.fuzzel}" "--dmenu"'';
  fontOr = default: if font == null then default else font;
  withFont =
    name: path: from:
    if font == null then
      builtins.path { inherit path name; }
    else
      pkgs.writeText name (builtins.replaceStrings [ from ] [ font ] (builtins.readFile path));
in
{
  ghostty = {
    settings = {
      background = "272822";
      foreground = "ffffff";

      cursor-color = "ffffff";
      cursor-text = "000000";

      palette = [
        "0=#272822"
        "1=#F92672"
        "2=#82B414"
        "3=#FD971F"
        "4=#268BD2"
        "5=#8C54FE"
        "6=#56C2D5"
        "7=#FFFFFF"

        "8=#5C5C5C"
        "9=#FF5995"
        "10=#A6E22E"
        "11=#E6DB74"
        "12=#62ADE3"
        "13=#AE81FF"
        "14=#66D9EF"
        "15=#CCCCCC"
      ];

      bold-is-bright = true;

      confirm-close-surface = false;

      font-family = fontOr "Terminus (TTF)";
      font-size = 9;
      font-style-italic = "Bold";
      adjust-cell-height = -2;

      window-width = 80;
      window-height = 24;

      window-padding-x = 2;
      window-padding-y = 2;

      mouse-scroll-multiplier = 3;
    };
  };
  tmux = {
    "tmux.conf".path = builtins.path {
      path = ./config/tmux/tmux.conf;
      name = "tmux.conf";
    };
  };
  mako = {
    configFile.path = withFont "mako-config" ./config/mako/config "Terminus";
  };
  zsh = {
    # own the whole config: skip the host's /etc/zprofile and /etc/zshrc so
    # the shell behaves the same everywhere. /etc/zshenv is read before this
    # and still provides a nixos host's session environment (PATH, fpath)
    ".zshenv".content = ''
      setopt no_global_rcs
    '';
    ".zshrc".content = ''
      # what nixos' /etc/zshrc used to provide

      if [[ "$TERM" == dumb ]]; then
        unsetopt zle prompt_cr prompt_subst
        PS1='$ '
        return
      fi

      # keyboard defaults (was /etc/zinputrc)
      [[ -n "$terminfo[khome]" ]] && bindkey "$terminfo[khome]" beginning-of-line
      [[ -n "$terminfo[kend]" ]] && bindkey "$terminfo[kend]" end-of-line
      [[ -n "$terminfo[kich1]" ]] && bindkey "$terminfo[kich1]" overwrite-mode
      [[ -n "$terminfo[kdch1]" ]] && bindkey "$terminfo[kdch1]" delete-char
      [[ -n "$terminfo[kpp]" ]] && bindkey "$terminfo[kpp]" beginning-of-buffer-or-history
      [[ -n "$terminfo[knp]" ]] && bindkey "$terminfo[knp]" end-of-buffer-or-history

      # direnv from the environment, not baked in: direnv's install checks run
      # under zsh, so referencing it from the wrapped zsh would cycle in the
      # host overlay
      (( $+commands[direnv] )) && eval "$(direnv hook zsh)"

      # nix-index command-not-found, on machines that carry the database
      if (( $+commands[nix-locate] )); then
        _cnf="''${commands[nix-locate]:A:h}/../etc/profile.d/command-not-found.sh"
        [[ -f "$_cnf" ]] && source "$_cnf"
        unset _cnf
      fi

      (( $+commands[dircolors] )) && eval "$(dircolors -b)"

      alias l='ls -alh'
      alias ll='ls -l'

      ${builtins.readFile ./config/zsh/zshrc}

      autoload -U bashcompinit && bashcompinit

      # oh-my-zsh defaults
      setopt auto_cd auto_pushd pushd_ignore_dups pushdminus interactive_comments
      setopt complete_in_word always_to_end
      setopt hist_ignore_space hist_expire_dups_first
      setopt long_list_jobs multios
      unsetopt flowcontrol
      zstyle ':completion:*:*:*:*:*' menu select
      zstyle ':completion:*' list-colors ""
      zstyle ':completion:*' special-dirs true
      : "''${PAGER:=less}" "''${LESS:=-R}"
      export PAGER LESS
      bindkey -M viins '^?' backward-delete-char
      bindkey -M vicmd '^?' backward-delete-char
      bindkey -M viins '^[[1;5C' forward-word
      bindkey -M viins '^[[1;5D' backward-word
      bindkey -M viins '^[[3;5~' kill-word
      bindkey -M vicmd '^[[1;5C' forward-word
      bindkey -M vicmd '^[[1;5D' backward-word
      bindkey -M vicmd '^[[3;5~' kill-word
      bindkey -M viins '^[[3~' delete-char
      bindkey -M vicmd '^[[3~' delete-char
      bindkey -M viins '^[[H' beginning-of-line
      bindkey -M viins '^[[F' end-of-line

      # terminal title + cwd reporting
      if [[ "$TERM" != (dumb|linux) ]]; then
        autoload -Uz add-zsh-hook
        _termtitle_precmd() {
          print -rn -- $'\e]2;'"''${(%):-%~}"$'\a'
          print -rn -- $'\e]7;file://'"$HOST$PWD"$'\a'
        }
        _termtitle_preexec() { print -rn -- $'\e]2;'"$1"$'\a' }
        add-zsh-hook precmd _termtitle_precmd
        add-zsh-hook preexec _termtitle_preexec
      fi

      source ${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
      source ${pkgs.zsh-history-substring-search}/share/zsh-history-substring-search/zsh-history-substring-search.zsh

      for m in emacs viins vicmd; do
        [[ -n "$terminfo[kcuu1]" ]] && bindkey -M $m "$terminfo[kcuu1]" history-substring-search-up
        [[ -n "$terminfo[kcud1]" ]] && bindkey -M $m "$terminfo[kcud1]" history-substring-search-down
        bindkey -M $m '^[[A' history-substring-search-up
        bindkey -M $m '^[[B' history-substring-search-down
      done
    '';
  };
  fuzzel = {
    settings = {
      main = {
        font = "${fontOr "terminus"}:size=13,monospace";
      };
    };
  };
  alacritty.settings = {
    bell = {
      animation = "EaseOutExpo";
      duration = 0;
    };
    colors = {
      draw_bold_text_with_bright_colors = true;
    };
    colors.bright = {
      black = "0x5C5C5C";
      blue = "0x62ADE3";
      cyan = "0x66D9EF";
      green = "0xA6E22E";
      magenta = "0xAE81FF";
      red = "0xFF5995";
      white = "0xCCCCCC";
      yellow = "0xE6DB74";
    };
    colors.cursor = {
      cursor = "0xffffff";
      text = "0x000000";
    };
    colors.normal = {
      black = "0x272822";
      blue = "0x268BD2";
      cyan = "0x56C2D5";
      green = "0x82B414";
      magenta = "0x8C54FE";
      red = "0xF92672";
      white = "0xffffff";
      yellow = "0xFD971F";
    };
    colors.primary = {
      background = "0x272822";
      foreground = "0xffffff";
    };
    font.size = 7;
    font.bold = {
      family = fontOr "Terminus";
      style = "Bold";
    };
    font.glyph_offset = {
      x = 0;
      y = 0;
    };
    font.italic = {
      family = fontOr "Terminus";
      style = "Bold";
    };
    font.normal = {
      family = fontOr "Terminus";
      style = "normal";
    };
    font.offset = {
      x = 0;
      y = 0;
    };
    mouse.bindings = [
      {
        action = "PasteSelection";
        mouse = "Middle";
      }
    ];
    selection = {
      semantic_escape_chars = '',?`|:"' ()[]{}<>│┤├'';
    };
    window.dimensions = {
      columns = 80;
      lines = 24;
    };
    window.padding = {
      x = 2;
      y = 2;
    };
    scrolling.multiplier = 4;
  };
  waybar = {
    settings = import ./waybar.nix {
      inherit pkgs lib;
      compact = compactBar;
    };
    "style.css".path =
      let
        style = withFont "waybar-style.css" ./config/waybar/style.css "Terminus";
      in
      if compactBar then
        pkgs.concatText "waybar-style.css" [
          style
          ./config/waybar/compact.css
        ]
      else
        style;
  };
  noctalia = {
    # the whole config dir rather than the module's lone config.toml, the
    # palettes live in there too. changes made in the gui still land in
    # ~/.local/state/noctalia/settings.toml and win over this
    env.NOCTALIA_CONFIG_HOME = lib.mkForce "${pkgs.linkFarm "noctalia-config" [
      {
        name = "noctalia";
        path = builtins.path {
          path = ./config/noctalia;
          name = "noctalia";
        };
      }
    ]}";
    # secret-tool: the headroom plugin reads agy's session out of the keyring
    extraPackages = [ pkgs.libsecret ];
  };
  niri = {
    "config.kdl".content = ''
      input {
          touchpad {
              tap
              click-method "clickfinger"
          }
          ${lib.optionalString naturalMouseScroll ''
            mouse {
                natural-scroll
            }
          ''}
          focus-follows-mouse max-scroll-amount="10%"
      }

      output "eDP-1" {
          scale 1.0
      }

      layout {
          gaps ${toString gaps}
          center-focused-column "never"

          shadow {
              on
          }

          struts {
              left 20
              right 20
          }

          preset-column-widths {
              proportion 0.33333
              proportion 0.5
              proportion 0.66667
          }

          default-column-width { proportion 0.5; }

          border {
              width 2
              active-color "#7fc8ff"
              inactive-color "#505050"
          }

          focus-ring {
              off
          }
      }

      prefer-no-csd

      screenshot-path null

      animations {
          slowdown 0.5
      }

      window-rule {
          open-floating true

          geometry-corner-radius ${toString rounding}
          clip-to-geometry true
      }

      window-rule {
          match title="Syncthing Tray"
          open-floating true
          default-floating-position x=10 y=10 relative-to="top-right"
      }

      binds {
          Mod+Shift+Slash { show-hotkey-overlay; }

          Mod+Return { spawn "${lib.getExe pkgs.alacritty}"; }
          Mod+Space { spawn ${launcher}; }

          XF86AudioRaiseVolume allow-when-locked=true { spawn "${pkgs.wireplumber}/bin/wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "0.1+"; }
          XF86AudioLowerVolume allow-when-locked=true { spawn "${pkgs.wireplumber}/bin/wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "0.1-"; }
          XF86AudioMute        allow-when-locked=true { spawn "${pkgs.wireplumber}/bin/wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }
          XF86AudioMicMute     allow-when-locked=true { spawn "${pkgs.wireplumber}/bin/wpctl" "set-mute" "@DEFAULT_AUDIO_SOURCE@" "toggle"; }
          XF86AudioPlay        allow-when-locked=true { spawn "${lib.getExe pkgs.playerctl}" "play-pause"; }
          XF86AudioNext        allow-when-locked=true { spawn "${lib.getExe pkgs.playerctl}" "next"; }
          XF86AudioPrev        allow-when-locked=true { spawn "${lib.getExe pkgs.playerctl}" "previous"; }

          Mod+Q { close-window; }

          Mod+H     { focus-column-left; }
          Mod+J     { focus-window-or-workspace-down; }
          Mod+K     { focus-window-or-workspace-up; }
          Mod+L     { focus-column-right; }

          Mod+Shift+H     { move-column-left; }
          Mod+Shift+J     { move-window-down-or-to-workspace-down; }
          Mod+Shift+K     { move-window-up-or-to-workspace-up; }
          Mod+Shift+L     { move-column-right; }

          Mod+Home { focus-column-first; }
          Mod+End  { focus-column-last; }
          Mod+Ctrl+Home { move-column-to-first; }
          Mod+Ctrl+End  { move-column-to-last; }

          Mod+Ctrl+H     { focus-monitor-left; }
          Mod+Ctrl+J     { focus-monitor-down; }
          Mod+Ctrl+K     { focus-monitor-up; }
          Mod+Ctrl+L     { focus-monitor-right; }

          Mod+Shift+Ctrl+Left  { move-column-to-monitor-left; }
          Mod+Shift+Ctrl+Down  { move-column-to-monitor-down; }
          Mod+Shift+Ctrl+Up    { move-column-to-monitor-up; }
          Mod+Shift+Ctrl+Right { move-column-to-monitor-right; }
          Mod+Shift+Ctrl+H     { move-column-to-monitor-left; }
          Mod+Shift+Ctrl+J     { move-column-to-monitor-down; }
          Mod+Shift+Ctrl+K     { move-column-to-monitor-up; }
          Mod+Shift+Ctrl+L     { move-column-to-monitor-right; }

          Mod+O      { focus-workspace-down; }
          Mod+I        { focus-workspace-up; }
          Mod+Shift+O         { move-workspace-down; }
          Mod+Shift+I         { move-workspace-up; }

          Mod+Ctrl+Shift+O         { move-workspace-to-monitor-right; }
          Mod+Ctrl+Shift+I         { move-workspace-to-monitor-left; }

          Mod+WheelScrollDown      cooldown-ms=150 { focus-workspace-down; }
          Mod+WheelScrollUp        cooldown-ms=150 { focus-workspace-up; }
          Mod+Ctrl+WheelScrollDown cooldown-ms=150 { move-column-to-workspace-down; }
          Mod+Ctrl+WheelScrollUp   cooldown-ms=150 { move-column-to-workspace-up; }

          Mod+WheelScrollRight      { focus-column-right; }
          Mod+WheelScrollLeft       { focus-column-left; }
          Mod+Ctrl+WheelScrollRight { move-column-right; }
          Mod+Ctrl+WheelScrollLeft  { move-column-left; }

          Mod+Shift+WheelScrollDown      { focus-column-right; }
          Mod+Shift+WheelScrollUp        { focus-column-left; }
          Mod+Ctrl+Shift+WheelScrollDown { move-column-right; }
          Mod+Ctrl+Shift+WheelScrollUp   { move-column-left; }

          Mod+T       { move-window-to-tiling; }
          Mod+S       { move-window-to-floating; }

          Mod+1 { focus-workspace 1; }
          Mod+2 { focus-workspace 2; }
          Mod+3 { focus-workspace 3; }
          Mod+4 { focus-workspace 4; }
          Mod+5 { focus-workspace 5; }
          Mod+6 { focus-workspace 6; }
          Mod+7 { focus-workspace 7; }
          Mod+8 { focus-workspace 8; }
          Mod+9 { focus-workspace 9; }
          Mod+Ctrl+1 { move-column-to-workspace 1; }
          Mod+Ctrl+2 { move-column-to-workspace 2; }
          Mod+Ctrl+3 { move-column-to-workspace 3; }
          Mod+Ctrl+4 { move-column-to-workspace 4; }
          Mod+Ctrl+5 { move-column-to-workspace 5; }
          Mod+Ctrl+6 { move-column-to-workspace 6; }
          Mod+Ctrl+7 { move-column-to-workspace 7; }
          Mod+Ctrl+8 { move-column-to-workspace 8; }
          Mod+Ctrl+9 { move-column-to-workspace 9; }

          Mod+BracketLeft  { consume-or-expel-window-left; }
          Mod+BracketRight { consume-or-expel-window-right; }

          Mod+Comma  { consume-window-into-column; }
          Mod+Period { expel-window-from-column; }

          Mod+R { switch-preset-column-width; }
          Mod+Shift+R { switch-preset-window-height; }
          Mod+Ctrl+R { reset-window-height; }
          Mod+F { maximize-column; }
          Mod+Shift+F { fullscreen-window; }
          Mod+C { center-column; }

          Mod+Minus { set-column-width "-10%"; }
          Mod+Equal { set-column-width "+10%"; }
          Mod+Shift+Minus { set-window-height "-10%"; }
          Mod+Shift+Equal { set-window-height "+10%"; }

          Mod+Slash {
              spawn "${
                builtins.path {
                  path = ./bin/niri-rename-workspace;
                  name = "niri-rename-workspace";
                }
              }" ${dmenu};
          }

          ${lib.optionalString (machine ? touchscreen) ''
            Mod+P { spawn-sh "if systemctl --user is-active --quiet touchscreen-touchpad; then systemctl --user stop touchscreen-touchpad; else systemctl --user start touchscreen-touchpad; fi"; }
          ''}
      }

      ${lib.concatMapStringsSep "\n" (p: ''spawn-at-startup "${lib.getExe p}"'') shell}
      spawn-at-startup "${lib.getExe pkgs.xwayland-satellite}"
      spawn-at-startup "${lib.getExe pkgs.swaybg}" "-i" ".config/wallpaper"
      spawn-at-startup "${lib.getExe pkgs.swayidle}" "-w" "timeout" "300" "niri msg action power-off-monitors"

      environment {
          QT_QPA_PLATFORM "wayland"
          DISPLAY ":0"
      }

      layer-rule {
        match namespace="${if noctalia then "^noctalia-notification$" else "^notifications$"}"

        block-out-from "screencast"
      }

      ${lib.optionalString noctalia ''
        // blur what's really under the bar and its panels, windows included.
        // the default only ever shows a blurred wallpaper
        layer-rule {
          match namespace="^noctalia-(bar-.+|panel|attached-panel|notification|osd|dock)$"

          background-effect {
            xray false
          }
        }
      ''}
    '';
  };
}
