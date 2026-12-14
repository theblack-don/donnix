# Declared user-profile packages for nixnix. Each entry is one normal
# `nix profile` element. Bare names mean "${nixpkgs}#<name>".
# Derived from ~/.config/dcli/hosts/nixnix.nix; see hosts/nixnix/README.md.
{
  nixpkgs = "nixpkgs/nixpkgs-unstable";
  allowUnfree = true;
  prune = true;           # dcli nixnix had auto_prune = true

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
    "celluloid"
    "herdr"
    "herdr-core"
    "jq"
    "vesktop"
    "nix-output-monitor"
    "herdr-desktop"
    "xdg-desktop-portal-gtk"
    "opencode"
    "chromium"
    "ffmpeg"
    "mangohud"
    "goverlay"
    "boxflat"
    "noctalia"
    "xdg-desktop-portal-umbriel"

    # upstream flakes
    "github:amaanq/helium-flake#default"
    "github:mroboff/vm-curator#default"
    "github:linuxgamerlife/lgl-papercutter#default"
    "github:linuxgamerlife/lgl-emoji-picker#default"
    "github:linuxgamerlife/lgl-scheduler-manager#default"
    "github:linuxgamerlife/lgl-luciole#default"
    "github:linuxgamerlife/lgl-text-editor#default"
    "github:NousResearch/hermes-agent#minimal"

    # local projects
    "path:/home/don/Projects/kwepaperpicker#quickshell"
    "path:/home/don/Projects/kwepaperpicker#kwepaperpicker"
    "git+file:///home/don/Projects/gyro4u#gyro4u"
    "path:/home/don/Projects/umbriel-settings#umbriel-settings"
    "git+file:///home/don/Projects/dcli-bootc#default"
    "git+file:///home/don/Projects/kwelix#default"
    "git+file:///home/don/Projects/kineticwe?ref=kineticwe-2.0&shallow=1#xdg-desktop-portal-kwe"
    "path:/home/don/Projects/firebot-nix#firebot"
  ];
}
