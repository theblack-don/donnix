{ pkgs, ... }:

{
  # Fish as the login shell.
  programs.fish.enable = true;
  users.users.don.shell = pkgs.fish;

  # input: veadotube; ydotool: fifine deck; kvm: QEMU/vm-curator.
  users.users.don.extraGroups = [ "input" "ydotool" "kvm" ];

  # AppImage support (fifine Control Deck).
  programs.appimage.enable = true;
  programs.appimage.binfmt = true;
  # Qt6 xcb fallback needs libxcb-cursor inside the FHS.
  programs.appimage.package = pkgs.appimage-run.override {
    extraPkgs = pkgs: [ pkgs.xcb-util-cursor ];
  };

  # ydotoold system daemon for the deck's hotkey buttons.
  programs.ydotool.enable = true;

  # fifine deck udev rules; 70 so uaccess applies before systemd seat rules.
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-fifine-deck.rules"
      "SUBSYSTEM==\"usb\", ATTR{idVendor}==\"3142\", MODE=\"0660\", GROUP=\"users\", TAG+=\"uaccess\"\nKERNEL==\"hidraw*\", ATTRS{idVendor}==\"3142\", MODE=\"0660\", GROUP=\"users\", TAG+=\"uaccess\"\n")
    # GameSir Tarantula Pro vendor HID interface; hidraw is root-only otherwise.
    (pkgs.writeTextDir "etc/udev/rules.d/70-gyro4u.rules"
      "SUBSYSTEM==\"hidraw\", ATTRS{idVendor}==\"3537\", ATTRS{idProduct}==\"103e\", MODE=\"0664\", GROUP=\"input\", TAG+=\"uaccess\"\n")
  ];

  hardware.steam-hardware.enable = true;

  services.xserver.enable = true;
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  services.printing.enable = true;

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  networking.networkmanager.enable = true;

  nix.settings.auto-optimise-store = true;
  nix.settings.substituters = [ "https://nix.unom.io" ];
  nix.settings.trusted-public-keys = [ "punktfunk-cache-1:yhOJmHxzg6tzXpxSFzlYn6Pc6r0jHprsWqt8MZC654o=" ];
  nix.settings.extra-substituters = [ "https://noctalia.cachix.org" ];
  nix.settings.extra-trusted-public-keys = [
    "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
  ];
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };
}
