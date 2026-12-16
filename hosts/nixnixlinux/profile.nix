# Declared user-profile packages for nixnixlinux. Each entry is one normal
# `nix profile` element. Bare names mean "${nixpkgs}#<name>".
{
  nixpkgs = "nixpkgs/nixpkgs-unstable";
  allowUnfree = true;
  prune = false;          # dcli nixtop had auto_prune = false

  packages = [
    # nixpkgs
    "helix"
    "ghostty"
    "kitty"
    "mpvpaper"
    "fastfetch"
    "matugen"
    "zed-editor"
    "btop"
    "gh"
    "eza"
    "htop"
    "nil"
    "nixd"
    "zoxide"
    "mpv"
    "goverlay"
    "mangohud"
    "nix-output-monitor"
    "tuios"
    "herdr-desktop"
    "xdg-desktop-portal-gtk"
    "opencode"
    "chromium"
    "ffmpeg"
    "noctalia"
    "xdg-desktop-portal-umbriel"

    # upstream flakes
    "github:amaanq/helium-flake#default"
    "github:mroboff/vm-curator#default"
    "github:linuxgamerlife/lgl-papercutter#default"
    "github:linuxgamerlife/lgl-emoji-picker#default"
    "github:linuxgamerlife/lgl-scheduler-manager#default"
    "github:linuxgamerlife/lgl-luciole#default"

    # local projects
    "path:/home/don/Projects/kwepaperpicker/nix#quickshell"
    "path:/home/don/Projects/kwepaperpicker/nix#kwepaperpicker"
    "path:/home/don/Projects/gyro4u#gyro4u"
    "path:/home/don/Projects/umbriel-settings#umbriel-settings"
    "git+file:///home/don/Projects/kineticwe?ref=kineticwe-2.0&shallow=1#xdg-desktop-portal-kwe"

    # previously ad-hoc, now declared
    "bibata-cursors"
    "jq"
  ];
}
