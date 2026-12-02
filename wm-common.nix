# Shared configuration for the Wayland compositors (sway, Hyprland).
#
# Anything both compositors need - the status line, the launcher theme,
# the colour palette - lives here so the two sessions cannot drift apart.
{ config, pkgs, lib, ... }:

let
  # The same colours the console is configured with, kept in one place
  # so the bars, the launcher and the borders all agree.
  colors = {
    bg = "1c1c1c";
    red = "af5f5f";
    green = "5faf5f";
    yellow = "af875f";
    blue = "5f87af";
    magenta = "af87af";
    cyan = "5f8787";
    fg = "9e9e9e";
    brightBg = "767676";
  };

  # status-line.sh reads its palette from the environment so the same
  # file stays runnable outside of Nix for debugging. writeTextFile with
  # an explicit destination is used instead of writeShellScriptBin so the
  # result lands at $out/bin/wm-status and stays syntax-checked by the
  # build (lib.getExe' resolves correctly).
  statusScript = pkgs.writeTextFile {
    name = "wm-status";
    destination = "/bin/wm-status";
    executable = true;
    text = "#!${pkgs.bash}/bin/bash\n" + ''
      export WM_C_BG="#${colors.bg}"
      export WM_C_FG="#${colors.fg}"
      export WM_C_DIM="#${colors.brightBg}"
      export WM_C_BLUE="#${colors.blue}"
      export WM_C_CYAN="#${colors.cyan}"
      export WM_C_GREEN="#${colors.green}"
      export WM_C_YELLOW="#${colors.yellow}"
      export WM_C_RED="#${colors.red}"
      export WM_C_MAGENTA="#${colors.magenta}"
    '' + builtins.readFile ./status-line.sh;
    checkPhase = ''
      ${pkgs.stdenv.shellDryRun} $out/bin/wm-status

      # Run every section against exactly the PATH a unit provides -
      # nothing else, so a dependency that is missing from
      # statusRuntimeDeps cannot be silently satisfied by the build
      # environment. A segment whose command is absent does not fail
      # loudly, it just renders empty, so without this the breakage
      # would only surface as a blank part of the bar at runtime.
      export PATH="${statusCheckPath}/bin"
      export XDG_RUNTIME_DIR="$TMPDIR/wm-status-check"
      mkdir -p "$XDG_RUNTIME_DIR"

      # Group the invocations so their stderr is piped into the filter. As
      # separate statements the invocations write straight into the command
      # substitution and grep read the build's stdin instead, so it matched
      # nothing and $missing held the entire unfiltered stderr of every run
      # - which trips this guard on any stderr at all, not just a missing
      # dependency, and reports it as "missing runtime dependencies".
      missing=$(
        {
          for section in net disk cpu mem vol time; do
            $out/bin/wm-status --once --section "$section" 2>&1 >/dev/null || true
          done
          $out/bin/wm-status --once 2>&1 >/dev/null || true
        } | grep -oE '[A-Za-z0-9_.-]+: command not found' || true
      )

      if [ -n "$missing" ]; then
        echo "wm-status is missing runtime dependencies:" >&2
        echo "$missing" | sort -u >&2
        echo "Add them to statusRuntimeDeps in wm-common.nix." >&2
        exit 1
      fi
    '';
  };

  # The dropdown shown when a bar segment is clicked, plus the keybindings
  # cheat sheet (--section binds). Same shape as statusScript: an explicit
  # destination under $out/bin so lib.getExe resolves, and a checkPhase so
  # a panel that renders nothing fails the build rather than surfacing as
  # a blank popup at runtime.
  panelScript = pkgs.writeTextFile {
    name = "wm-panel";
    destination = "/bin/wm-panel";
    executable = true;
    text = "#!${pkgs.bash}/bin/bash\n" + ''
      export WM_C_BG="#${colors.bg}"
      export WM_C_FG="#${colors.fg}"
      export WM_C_DIM="#${colors.brightBg}"
      export WM_C_BLUE="#${colors.blue}"
      export WM_C_CYAN="#${colors.cyan}"
      export WM_C_GREEN="#${colors.green}"
      export WM_C_YELLOW="#${colors.yellow}"
      export WM_C_RED="#${colors.red}"

      # hyprlauncher and dust are resolved at build time. The panels call
      # them by bare name, so they have to be on PATH here as well as in
      # the unit, and the check below runs with the unit's PATH to prove it.
      # Prepend to the existing PATH rather than replacing it so interactive
      # actions from the binds section can still launch session programs.
      export PATH="${pkgs.hyprlauncher}/bin:${pkgs.dust}/bin:${pkgs.util-linux}/bin:${statusCheckPath}/bin:''${PATH:-/run/current-system/sw/bin}"
      export WM_PANEL_LAUNCHER="${pkgs.hyprlauncher}/bin/hyprlauncher"
    '' + builtins.readFile ./status-panel.sh;

    checkPhase = ''
      runHook preCheck

      # The script's own PATH is baked into its shebang preamble, which
      # only applies once it is executed; the build environment is
      # separate. Reuse the same PATH here so the check exercises exactly
      # what the session will get.
      export PATH="${pkgs.hyprlauncher}/bin:${pkgs.dust}/bin:${pkgs.util-linux}/bin:${statusCheckPath}/bin"

      # Every panel must produce pango markup with real content. A panel
      # that silently renders nothing is the failure mode that matters
      # here: a click would open an empty window that looks like the
      # handler is broken, which is exactly how the earlier bcal/nmcli
      # mix-up went unnoticed.
      # Rendered text must not be stored in `out`: that is the build's
      # output path, and overwriting it breaks every later invocation and
      # the final install. (This exact mistake has now been made twice.)
      for section in net disk cpu mem vol time binds; do
        rendered=$("$out/bin/wm-panel" --section "$section" --list 2>/dev/null)
        if [ -z "$rendered" ]; then
          echo "wm-panel: section $section rendered nothing" >&2
          exit 1
        fi
        if ! printf '%s' "$rendered" | grep -q '<span foreground='; then
          echo "wm-panel: section $section produced no markup" >&2
          printf '%s\n' "$rendered" | head -5 >&2
          exit 1
        fi
        if printf '%s' "$rendered" | grep -q 'command not found'; then
          echo "wm-panel: section $section is missing a runtime dependency" >&2
          exit 1
        fi
        echo "ok    $section"
      done

      # The popup has to be wired to hyprlauncher.
      if ! $out/bin/wm-panel --section net --dry-run 2>/dev/null | grep -q 'hyprlauncher'; then
        echo "wm-panel: --dry-run did not print a hyprlauncher command line" >&2
        exit 1
      fi

      runHook postCheck
    '';
  };

  # Commands status-line.sh shells out to. They are all in
  # environment.systemPackages, so an interactive shell or a compositor
  # session finds them, but a systemd unit's default PATH is only
  # coreutils, findutils, gnugrep, gnused and systemd - not enough. Any
  # unit that runs the status script has to add these, or the net, disk
  # and volume segments silently come back empty.
  statusRuntimeDeps =
    with pkgs;
    [
      gawk
      curl
      iproute2
      wireplumber
      procps
    ];

  # The PATH a nixpkgs systemd user unit gets by default: coreutils,
  # findutils, gnugrep, gnused and systemd. Deliberately not enough on
  # its own for the status script.
  statusUnitDefaultPath =
    let
      inherit (pkgs) coreutils findutils gnugrep gnused systemd;
    in
    pkgs.buildEnv {
      name = "wm-status-unit-default-path";
      paths = [
        coreutils
        findutils
        gnugrep
        gnused
        systemd
      ];
    };

  # Exactly what a unit gets once statusRuntimeDeps is added, which is
  # what the check below exercises.
  statusCheckPath = pkgs.buildEnv {
    name = "wm-status-check-path";
    paths = statusRuntimeDeps ++ [ statusUnitDefaultPath ];
  };

  # Dock theme, previously only reachable through a commented-out
  # `ln -sf` in sway.nix. It is now baked into the wrapper.
  nwgDockStyle = pkgs.writeText "nwg-dock-style.css" ''
    window {
        background-color: rgba(234, 253, 240, 0.9);
        border: 2px solid #99e1d0;
        border-radius: 10px;
    }
    #box {
        padding: 4px;
    }
    image {
        padding: 4px;
        margin: 0px 4px;
    }
    image:hover {
        background-color: #7897e8;
        border-radius: 6px;
    }
  '';

  themedNwgDock = pkgs.symlinkJoin {
    name = "nwg-dock-custom";
    paths = [ pkgs.nwg-dock ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/nwg-dock --add-flags "-s ${nwgDockStyle}"
    '';
  };

  # Wallpaper rotation. awww is a layer-shell client, so it works the same
  # under sway and Hyprland and the one script serves both sessions.
  installScript =
    name: path:
    pkgs.runCommand name { } ''
      install -Dm755 ${path} $out/bin/${name}
    '';

  wallpaperChanger = installScript "wallpaper-changer" ./wallpaper-changer.pl;

  audioSwitchScript = pkgs.writeShellScriptBin "audio-switch" ''
    set -uo pipefail
    export PATH="${pkgs.wireplumber}/bin:${pkgs.gawk}/bin:${pkgs.gnused}/bin:${pkgs.gnugrep}/bin:${pkgs.coreutils}/bin:''${PATH:-/run/current-system/sw/bin}"

    find_sink_id() {
      local pattern="$1"
      local line id node_name
      while IFS= read -r line; do
        [ -n "$line" ] || continue
        local rest="''${line#*"*"}"
        [ "$rest" = "$line" ] && rest="$line"
        rest=$(printf '%s' "$rest" | sed -e 's/^[[:space:]│├─└]*//')
        id="''${rest%%.*}"
        node_name=$(wpctl inspect "$id" 2>/dev/null | awk -F'"' '/node\.name/ {print $2; exit}')
        if printf '%s\n%s\n' "$node_name" "$rest" | grep -qiE "$pattern"; then
          printf '%s' "$id"
          return 0
        fi
      done < <(wpctl status 2>/dev/null | awk '
        /^Audio/ { in_audio=1; next }
        /^(Video|Settings)/ { in_audio=0 }
        in_audio && /Sinks:/ { in_sinks=1; next }
        in_audio && in_sinks && /(Sources:|Filters:|Streams:)/ { in_sinks=0 }
        in_audio && in_sinks && /[0-9]+\./ { print }
      ')
      return 1
    }

    current_sink_name() {
      wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk -F'"' '/node\.name/ {print $2; exit}'
    }

    current_sink_desc() {
      wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk -F'"' '/node\.description/ {print $2; exit}'
    }

    cmd="''${1:-toggle}"
    case "$cmd" in
      speakers|usb)
        if id=$(find_sink_id "Jieli|USB Speakers"); then
          wpctl set-default "$id"
          echo "Switched audio output to: USB Speakers (sink $id)"
        else
          echo "Error: USB Speakers sink not found" >&2
          exit 1
        fi
        ;;
      receiver|rcv|jack|pci)
        if id=$(find_sink_id "pci-0000_0f_00\.4|Starship|ALC897|Receiver"); then
          wpctl set-default "$id"
          echo "Switched audio output to: Receiver [Mini-Jack] (sink $id)"
        else
          echo "Error: Receiver (Mini-Jack) sink not found" >&2
          exit 1
        fi
        ;;
      bt|bluetooth)
        if id=$(find_sink_id "bluez"); then
          wpctl set-default "$id"
          echo "Switched audio output to: Bluetooth (sink $id)"
        else
          echo "Error: No connected Bluetooth audio sink found" >&2
          exit 1
        fi
        ;;
      toggle)
        cur=$(current_sink_name)
        case "$cur" in
          *Jieli*)
            exec "$0" receiver
            ;;
          *)
            exec "$0" speakers
            ;;
        esac
        ;;
      status|list)
        echo "Default output: $(current_sink_desc) [$(current_sink_name)]"
        echo ""
        wpctl status | awk '
          /^Audio/ { in_audio=1; next }
          /^(Video|Settings)/ { in_audio=0 }
          in_audio && /Sinks:/ { in_sinks=1; print "Available Sinks:"; next }
          in_audio && in_sinks && /(Sources:|Filters:|Streams:)/ { in_sinks=0 }
          in_audio && in_sinks && NF { print }
        '
        ;;
      menu|panel)
        exec ${panelScript}/bin/wm-panel --section vol
        ;;
      -h|--help|help)
        echo "Usage: audio-switch [speakers|receiver|bt|toggle|status|menu]"
        echo ""
        echo "Commands:"
        echo "  speakers   Switch to USB Speakers (default)"
        echo "  receiver   Switch to Receiver (Mini-Jack)"
        echo "  bt         Switch to connected Bluetooth sink"
        echo "  toggle     Toggle between USB Speakers and Receiver"
        echo "  status     Show current default sink and all available sinks"
        echo "  menu       Open interactive audio output picker (wm-panel)"
        ;;
      *)
        echo "Unknown command: $cmd" >&2
        echo "Usage: audio-switch [speakers|receiver|bt|toggle|status|menu]" >&2
        exit 2
        ;;
    esac
  '';
in
{
  options.wayland = {
    colors = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      description = "Habamax palette shared by the console, bars and window borders.";
    };

    statusBar = lib.mkOption {
      type = lib.types.package;
      description = ''
        Status line shared by sway's bar and Hyprland's waybar. Emits
        pango markup, so both bars colour the same segments.
      '';
    };

    launcher = lib.mkOption {
      type = lib.types.package;
      description = "hyprlauncher package shared by the Wayland sessions.";
    };

    nwgDock = lib.mkOption {
      type = lib.types.package;
      description = "nwg-dock, preloaded with the shared dock stylesheet.";
    };

    wallpaperChanger = lib.mkOption {
      type = lib.types.package;
      description = ''
        Rotates ~/Pictures/Wallpaper through awww. Shared by both
        compositors so they show the same wallpaper at the same time.
      '';
    };

    panel = lib.mkOption {
      type = lib.types.package;
      description = ''
        Dropdown shown when a bar segment is clicked (or when the keybindings
        cheat sheet is opened), rendered with hyprlauncher in dmenu mode.
        Takes --section net|disk|cpu|mem|vol|time|binds.
      '';
    };

    audioSwitch = lib.mkOption {
      type = lib.types.package;
      description = ''
        Helper script (audio-switch) to switch PipeWire default sink between
        USB Speakers, Receiver (Mini-Jack), and Bluetooth.
      '';
    };

    statusRuntimeDeps = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = ''
        Programs status-line.sh needs on PATH. A systemd unit running
        the status script must add these to its `path`, because the
        default unit PATH does not include them.
      '';
    };
  };

  config = {
    wayland = {
      inherit colors;
      statusBar = statusScript;
      panel = panelScript;
      launcher = pkgs.hyprlauncher;
      nwgDock = themedNwgDock;
      wallpaperChanger = wallpaperChanger;
      audioSwitch = audioSwitchScript;
      statusRuntimeDeps = statusRuntimeDeps;
    };

    # Both compositors reach these through the session PATH.
    environment.systemPackages = [
      config.wayland.statusBar
      config.wayland.panel
      config.wayland.launcher
      config.wayland.wallpaperChanger
      config.wayland.audioSwitch
    ];
  };
}
