{ pkgs, ... }:

{
  # Ported from dcli nixos.system_packages (dcli-system.nix:230-271).
  # User apps are installed imperatively; see packages.txt.
  environment.systemPackages = with pkgs; [
    git
    curl
    wget
    skopeo
    wl-clipboard
    wireguard-tools
    smartmontools
    wtype
    playerctl
    (python3.withPackages (ps: [ ps.dbus-python ps.pygobject3 ps.xlib ]))
    telegram-desktop
    nemo-fileroller
    kdePackages.ark
    gnome-keyring
    seahorse
    qemu
    swtpm
    virt-viewer
    passt
    dnsmasq
    hunspellDicts.en_US
    hunspell
    adwaita-icon-theme
    gsettings-desktop-schemas
    kdePackages.milou
    kdePackages.breeze-icons
    kdePackages.spectacle
    kdePackages.qqc2-desktop-style
    adw-gtk3
    hwdata
    xwayland
    xdg-desktop-portal
    xdg-user-dirs
    python3
    procps
    psmisc
    usbutils
    evtest
    linuxConsoleTools
    jstest-gtk
    sdl-jstest
    bashInteractive
    qt6.qttools
    qt6Packages.qt6ct
    libsForQt5.qt5ct
  ];
}
