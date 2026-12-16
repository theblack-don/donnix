{ config, inputs, pkgs, ... }:

let
  unstablePkgs = import inputs.nixpkgs-unstable.outPath {
    system = pkgs.stdenv.hostPlatform.system;
    config = pkgs.config // { allowUnfree = true; };
  };

  # Steam with Millennium theming, from the pinned unstable nixpkgs.
  steamPackage = unstablePkgs.steamWithMillennium.override {
    extraPreBwrapCmds = "if test -n $LD_PRELOAD; then export LD_PRELOAD=${unstablePkgs.gcc.cc.lib}/lib/libstdc++.so.6:$LD_PRELOAD; else export LD_PRELOAD=${unstablePkgs.gcc.cc.lib}/lib/libstdc++.so.6; fi";
  };

  gaming-bigpicture = pkgs.writeShellApplication {
    name = "gaming-bigpicture";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
      pkgs.procps
      pkgs.util-linux
      config.programs.umbriel.package
    ];
    text = ''
      pidfile="''${XDG_RUNTIME_DIR:-/tmp}/gaming-bigpicture.pid"

      is_running() {
        [ -f "$pidfile" ] || return 1
        local pid comm
        pid=$(<"$pidfile")
        [[ "$pid" =~ ^[0-9]+$ ]] || return 1
        kill -0 "$pid" 2>/dev/null || return 1
        comm=$(ps -p "$pid" -o comm= 2>/dev/null || true)
        case "$comm" in
          gamescope|gamescope-wl) return 0 ;;
        esac
        return 1
      }

      stop_session() {
        if is_running; then
          local pid
          pid=$(<"$pidfile")
          # SIGTERM lets gamescope's reaper tear down Steam children; escalate if it hangs.
          kill -TERM "$pid" 2>/dev/null || true
          for _ in {1..10}; do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.5
          done
          if kill -0 "$pid" 2>/dev/null; then
            kill -KILL "$pid" 2>/dev/null || true
            for _ in {1..4}; do
              kill -0 "$pid" 2>/dev/null || break
              sleep 0.25
            done
          fi
        fi
        rm -f "$pidfile"
      }

      desktop_steam_running() {
        pgrep -x steam >/dev/null 2>&1
      }

      stop_desktop_steam() {
        desktop_steam_running || return 0
        timeout 10 ${steamPackage}/bin/steam -shutdown >/dev/null 2>&1 || true
        for _ in {1..20}; do
          desktop_steam_running || return 0
          sleep 0.5
        done
        pkill -TERM -x steam 2>/dev/null || true
        for _ in {1..10}; do
          desktop_steam_running || return 0
          sleep 0.25
        done
        pkill -KILL -x steam 2>/dev/null || true
        for _ in {1..4}; do
          desktop_steam_running || return 0
          sleep 0.25
        done
        if desktop_steam_running; then
          echo "gaming-bigpicture: desktop Steam is still running" >&2
          return 1
        fi
      }

      if [ "''${1:-}" = "--stop" ]; then
        stop_session
        exit 0
      fi

      if is_running; then
        stop_session
        exit 0
      fi

      rm -f "$pidfile"
      stop_desktop_steam || exit 1

      width=1920
      height=1080
      if size=$(umbriel outputs --json 2>/dev/null | jq -er '
        def dims:
          ((.modes // []) | map(select(.current == true)) | .[0]) as $m
          | if $m != null and ($m.width // 0) > 0 and ($m.height // 0) > 0 then "\($m.width) \($m.height)"
            else
              (.logical_size // {}) as $l
              | if ($l.width // 0) > 0 and ($l.height // 0) > 0 then "\($l.width) \($l.height)"
                else "1920 1080"
                end
            end;
        (map(select(.focused == true and .enabled == true)) | .[0])
        | if . == null then "1920 1080" else dims end
      ' 2>/dev/null); then
        read -r w h <<< "$size"
        if [[ "$w" =~ ^[0-9]+$ && "$h" =~ ^[0-9]+$ ]]; then
          width=$w
          height=$h
        fi
      fi

      # exec keeps $$ as the gamescope pid; drop CAP_SYS_NICE so Steam's bwrap does not abort on inherited capabilities.
      echo "$$" > "$pidfile"
      exec /run/wrappers/bin/gamescope --backend wayland --steam -f -W "$width" -H "$height" -- \
        setpriv --ambient-caps=-sys_nice --inh-caps=-sys_nice \
        ${pkgs.gamemode}/bin/gamemoderun ${steamPackage}/bin/steam -bigpicture
    '';
  };

  steamos-session-select = pkgs.writeShellApplication {
    name = "steamos-session-select";
    text = ''
      ${gaming-bigpicture}/bin/gaming-bigpicture --stop || true
    '';
  };
in
{
  programs.steam = {
    enable = true;
    package = steamPackage;
  };

  programs.gamemode = {
    enable = true;
    settings.general.renice = 10;
  };

  programs.gamescope = {
    enable = true;
    capSysNice = true;
  };

  environment.systemPackages = [ gaming-bigpicture steamos-session-select ];
}
