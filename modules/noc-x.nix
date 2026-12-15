{ config, pkgs, lib, inputs, ... }:

let
  home = config.users.users.don.home;

  # Upstream package.nix still uses pre-26.05 XCB attribute names.
  # Drop generated-headers alias target, invalid when built without git.
  noc-x = (pkgs.callPackage (inputs.noc-x.outPath + "/nix/package.nix") {
    rev = inputs.noc-x.rev or "unknown";
    xcb-util = pkgs.libxcb-util;
    xcb-util-image = pkgs.libxcb-image;
    xcb-util-renderutil = pkgs.libxcb-render-util;
  }).overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace meson.build \
        --replace-fail "alias_target('generated-headers', _generated_headers)" ""
    '';
  });

  bspwmrc = pkgs.writeShellScript "bspwmrc" ''
    printf 'Xcursor.theme: Bibata-Modern-Ice\nXcursor.size: 24\n' | ${pkgs.xrdb}/bin/xrdb -merge
    ${pkgs.xsetroot}/bin/xsetroot -xcf ${pkgs.bibata-cursors}/share/icons/Bibata-Modern-Ice/cursors/left_ptr 24
    for m in $(bspc query -M --names); do
        bspc monitor "$m" -d 1 2 3 4 5 6 7 8 9
    done
    bspc config focus_follows_pointer true
    bspc config window_gap 8
    bspc config border_width 2
    bspc config normal_border_color '#414942'
    bspc config active_border_color '#96d5a6'
    bspc config focused_border_color '#96d5a6'
    bspc config presel_feedback_color '#96d5a6'
    ${pkgs.numlockx}/bin/numlockx on || true
    for program in nx-picom noc-x; do
        if ! pgrep -u "$(id -u)" -x --env "DISPLAY=$DISPLAY" "$program" >/dev/null; then
            "$program" &
        fi
    done
  '';

  # Copy-once seed so Noc-X Settings can rewrite and reload keybinds.
  sxhkdrc = pkgs.writeText "sxhkdrc" ''
    # Shell
    super + space
        noc-x msg panel-toggle launcher
    super + shift + c
        noc-x msg panel-toggle clipboard
    super + shift + w
        noc-x msg panel-toggle wallpaper
    super + alt + s
        noc-x msg settings-toggle
    super + alt + r
        noc-x msg config-reload
    super + shift + b
        noc-x msg bar-toggle
    super + shift + d
        noc-x msg dock-toggle
    super + alt + w
        noc-x msg settings-open appearance
    super + r
        noc-x msg wallpaper-next
    alt + Tab
        noc-x msg window-switcher hold
    alt + shift + Tab
        noc-x msg window-switcher hold reverse
    super + l
        noc-x msg session lock
    ctrl + alt + Delete
        noc-x msg panel-toggle session
    super + alt + u
        noc-x msg settings-toggle

    # Applications / custom commands
    super + Return
        kitty
    super + ctrl + t
        kitty
    super + t
        ghostty --gtk-single-instance=true
    super + z
        /home/don/.local/bin/ghostty --title=TuiOS --class=com.tuios.TuiOS -e /home/don/.nix-profile/bin/tuios
    super + f
        lgl-luciole
    super + s
        steam
    super + d
        flatpak run com.discordapp.Discord
    super + b
        helium --enable-features=VaapiVideoDecoder,PlatformHEVCDecoderSupport
    super + o
        /run/current-system/sw/bin/flatpak run --branch=stable --arch=x86_64 --command=obs com.obsproject.Studio
    super + v
        /home/don/.local/bin/veadotube-mini
    super + g
        Telegram
    super + shift + f
        firebotv5
    super + alt + e
        lgl-emoji-picker
    super + alt + v
        kitty -e vm-curator
    super + ctrl + w
        lgl-papercutter
    ctrl + alt + f
        /home/don/Documents/fifine-control-deck-0.12.8-x86_64.AppImage
    super + ctrl + f
        kitty --hold fastfetch
    super + shift + x
        ghostty --wait-after-command -e ki
    super + alt + f
        ghostty --wait-after-command -e fastfetch
    super + alt + k
        ghostty -e kx
    alt + shift + w
        kwepaperpicker toggle
    ctrl + alt + shift + w
        kwepaperpicker
    super + h
        herdr-app
    super + alt + d
        gyro4u

    # Screenshots
    super + shift + s
        noc-x msg screenshot-region
    Print
        noc-x msg screenshot-fullscreen
    shift + Print
        noc-x msg screenshot-region
    alt + Print
        noc-x msg screenshot-window
    super + shift + a
        noc-x msg screenshot-annotate
    super + ctrl + a
        noc-x msg annotate

    # Window and tiling
    super + {Left,Down,Up,Right}
        bspc node -f {west,south,north,east}
    super + shift + {Left,Down,Up,Right}
        bspc node -s {west,south,north,east}
    super + w
        bspc node -t '~floating'
    ctrl + space
        bspc desktop -l next
    super + q
        bspc node -c
    super + ctrl + Escape
        bspc node -k
    alt + f
        bspc node -t '~fullscreen'
    super + a
        bspc node -g hidden
    super + k
        bspc node -g sticky

    # Workspaces and outputs
    super + {1-9}
        bspc desktop -f '^{1-9}'
    super + shift + {1-9}
        bspc node -d '^{1-9}'
    super + ctrl + Down
        bspc desktop -f next.local
    super + ctrl + Up
        bspc desktop -f prev.local
    super + button4
        bspc desktop -f prev.local
    super + button5
        bspc desktop -f next.local
    super + alt + button4
        bspc node -d prev.local
    super + alt + button5
        bspc node -d next.local
    super + ctrl + alt + Down
        bspc node -d next.local
    super + ctrl + alt + Up
        bspc node -d prev.local
    super + ctrl + Left
        bspc monitor -f west
    super + ctrl + Right
        bspc monitor -f east
    super + ctrl + shift + Left
        bspc node -m west --follow
    super + ctrl + shift + Right
        bspc node -m east --follow

    # Media, volume, brightness
    XF86AudioRaiseVolume
        noc-x msg volume-up
    XF86AudioLowerVolume
        noc-x msg volume-down
    XF86AudioMute
        noc-x msg volume-mute
    XF86AudioMicMute
        noc-x msg mic-mute
    XF86AudioPlay
        noc-x msg media toggle
    XF86AudioNext
        noc-x msg media next
    XF86AudioPrev
        noc-x msg media previous
    XF86AudioStop
        noc-x msg media stop
    shift + XF86AudioRaiseVolume
        noc-x msg volume-up 1
    shift + XF86AudioLowerVolume
        noc-x msg volume-down 1
    XF86MonBrightnessUp
        noc-x msg brightness-up
    XF86MonBrightnessDown
        noc-x msg brightness-down
  '';

  startSession = pkgs.writeShellScript "startSession" ''
    . /etc/profile
    if [ -f "$HOME/.profile" ]; then . "$HOME/.profile"; fi
    export XDG_SESSION_TYPE=x11 XDG_SESSION_DESKTOP=bspwm XDG_CURRENT_DESKTOP=bspwm
    export XAUTHORITY="''${XAUTHORITY:-$HOME/.Xauthority}"
    export XCURSOR_THEME=Bibata-Modern-Ice XCURSOR_SIZE=24
    unset WAYLAND_DISPLAY WAYLAND_SOCKET
    exec ${pkgs.xinit}/bin/startx
  '';

  sessionDesktop = pkgs.writeTextDir "share/wayland-sessions/noc-x-bspwm.desktop" ''
    [Desktop Entry]
    Name=Noc-X (bspwm)
    Comment=Noc-X desktop shell on bspwm (X11)
    Exec=${startSession}
    Type=Application
    DesktopNames=bspwm
  '';
in
{
  environment.systemPackages = [
    noc-x
    pkgs.sxhkd
    pkgs.i3lock
    pkgs.gtk3
    pkgs.xrandr
    pkgs.xset
    pkgs.setxkbmap
    pkgs.ddcutil
    pkgs.numlockx
    sessionDesktop
  ];

  services.xserver.windowManager.bspwm = {
    enable = true;
    configFile = bspwmrc;
    sxhkd.configFile = null;
  };

  services.xserver.displayManager.startx = {
    enable = true;
    generateScript = true;
    extraCommands = ''
      systemctl --user import-environment DISPLAY XAUTHORITY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP
    '';
  };

  systemd.tmpfiles.rules = [
    "d ${home}/.config/sxhkd 0755 don users -"
    "C ${home}/.config/sxhkd/sxhkdrc 0644 don users - ${sxhkdrc}"
  ];
}
