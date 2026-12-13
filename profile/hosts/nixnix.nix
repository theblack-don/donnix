# Declared user-profile packages for nixnix. Each entry is one normal
# `nix profile` element. Bare names mean "${nixpkgs}#<name>".
# Derived from ~/.config/dcli/hosts/nixnix.nix; see hosts/nixnix/README.md.
{
  nixpkgs = "nixpkgs/nixos-unstable";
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
    "herdr"
    "herdr-desktop"
    "nix-output-monitor"
    "xdg-desktop-portal-gtk"
    "opencode"
    "chromium"
    "ffmpeg"
    "noctalia"
    "xdg-desktop-portal-umbriel"
    "jq"

    # upstream flakes
    "github:amaanq/helium-flake#default"
    "github:mroboff/vm-curator#default"
    "github:linuxgamerlife/lgl-papercutter#default"
    "github:linuxgamerlife/lgl-emoji-picker#default"
    "github:linuxgamerlife/lgl-scheduler-manager#default"

    # local projects
    "path:/home/don/Projects/kwepaperpicker/nix#quickshell"
    "path:/home/don/Projects/kwepaperpicker/nix#kwepaperpicker"
    "path:/home/don/Projects/gyro4u#gyro4u"
    "path:/home/don/Projects/umbriel-settings#umbriel-settings"
    "git+file:///home/don/Projects/kineticwe?ref=kineticwe-2.0&shallow=1#xdg-desktop-portal-kwe"

    # TODO(nixnix): resolve these from `nix profile list` on nixnix.
    # firebot
    # kwelix
    # minimal

    # TODO(nixnix): lgl-text-editor is omitted (GitHub repo 404).
    # "github:linuxgamerlife/lgl-text-editor#default"

    # Dropped: dcli-bootc (COPR RPM only, not in nixpkgs).
  ];
}
