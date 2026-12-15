{ config, inputs, pkgs, ... }:

let
  unstablePkgs = import inputs.nixpkgs-unstable.outPath {
    system = pkgs.stdenv.hostPlatform.system;
    config = pkgs.config // { allowUnfree = true; };
  };
in
{
  imports = [
    ./hardware-configuration.nix
    ./packages.nix
    ../../modules/base.nix
    ../../modules/desktop.nix
    ../../modules/kineticwe.nix
    ../../modules/umbriel.nix
    ../../modules/noc-x.nix
    ../../modules/compositors
  ];

  my.compositors = {
    hyprland.enable = true;
    niri.enable = true;
    mango.enable = true;
  };

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Intel VT-x needs firmware support; load kvm-intel explicitly (installer omitted it).
  # uhid backs gyro4u's virtual DualSense.
  boot.kernelModules = [ "kvm-intel" "uhid" ];

  # /dev/uinput for virtual gamepad/keyboard/mouse output.
  hardware.uinput.enable = true;

  # /dev/uhid for gyro4u's virtual DualSense; uaccess grants the active user.
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-gyro4u-uhid.rules"
      "KERNEL==\"uhid\", SUBSYSTEM==\"misc\", MODE=\"0660\", GROUP=\"input\", TAG+=\"uaccess\"\n")

    # Sim racing: boxflat virtual devices and T-LCM joystick classification.
    # 70-* so TAG+="uaccess" is applied before systemd's 73-seat-late.rules.
    (pkgs.writeTextDir "etc/udev/rules.d/70-simracing.rules" ''
      SUBSYSTEM=="misc", KERNEL=="uinput", OPTIONS+="static_node=uinput", TAG+="uaccess"

      # T-LCM is 3 axes / 0 buttons; systemd otherwise tags it as an accelerometer.
      ACTION=="add|change", SUBSYSTEM=="input", ATTRS{idVendor}=="044f", ATTRS{idProduct}=="b371", ENV{ID_INPUT_ACCELEROMETER}="", ENV{ID_INPUT_JOYSTICK}="1", TAG+="uaccess"
    '')

    # Boxflat checks for this exact filename. uaccess is too late at 99-*, so
    # grant group input (don is already a member) instead.
    (pkgs.writeTextDir "etc/udev/rules.d/99-boxflat.rules" ''
      SUBSYSTEM=="tty", KERNEL=="ttyACM*", ATTRS{idVendor}=="346e", ACTION=="add|change", MODE="0660", GROUP="input"
    '')
  ];

  # NVIDIA RTX 4070; 615+ requires open kernel modules.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
    # Latest available; hashes from nixpkgs master's production branch.
    package = config.boot.kernelPackages.nvidiaPackages.mkDriver {
      version = "620.85.02";
      sha256_64bit = "sha256-fk2KHmkMo9S5vVZQ0ZRQuGTvlw600Kizp038uEOV5TQ=";
      sha256_aarch64 = "sha256-h30YwEDEoCJG7wpY3zQ9xgajWTrbn8NCvEnm/Tb4vfI=";
      openSha256 = "sha256-pMAfJikevW482raBJdRBfqMwP9tJemA2znTVJRumPCo=";
      settingsSha256 = "sha256-FNI2CPrH4Bwde4lHH4jiR8veuZLkz9mzJqnYfRRkMws=";
      persistencedSha256 = "sha256-VpnStvOPKS7teaUY3enObBuDSaS4F1p71ZyXBV8T8as=";
    };
  };

  # Steam with Millennium theming, from the pinned unstable nixpkgs.
  programs.steam = {
    enable = true;
    package = unstablePkgs.steamWithMillennium.override {
      extraPreBwrapCmds = "if test -n $LD_PRELOAD; then export LD_PRELOAD=${unstablePkgs.gcc.cc.lib}/lib/libstdc++.so.6:$LD_PRELOAD; else export LD_PRELOAD=${unstablePkgs.gcc.cc.lib}/lib/libstdc++.so.6; fi";
    };
  };

  # Dux Modular Shell — installed only, no autostart.
  programs.dms-shell = {
    enable = true;
    systemd.enable = false;
    package = inputs.dms.packages.${pkgs.system}.default;
  };

  networking.hostName = "nixnix";

  time.timeZone = "America/New_York";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  users.users.don = {
    isNormalUser = true;
    description = "don";
    extraGroups = [ "networkmanager" "wheel" ];
  };

  # Allow unfree packages.
  nixpkgs.config.allowUnfree = true;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  system.stateVersion = "26.05";
}
