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

  # AMD-V needs firmware support; load kvm-amd explicitly (installer omitted it).
  # uhid backs gyro4u's virtual DualSense.
  boot.kernelModules = [ "kvm-amd" "uhid" ];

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

  # Hybrid AMD/NVIDIA: RTX 3050 Ti at 0000:01:00.0, Radeon 680M at
  # 0000:34:00.0. The MUX is currently discrete; switch to Hybrid in BIOS
  # before expecting dGPU runtime suspend.
  hardware.graphics.enable = true;
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = true;

    prime = {
      offload.enable = true;
      offload.enableOffloadCmd = true;
      nvidiaBusId = "PCI:1:0:0"; # 0000:01:00.0
      amdgpuBusId = "PCI:52:0:0"; # 0000:34:00.0, 0x34 decimal = 52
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
    extraGroups = [ "networkmanager" "wheel" "video" "render" ];
  };

  # Allow unfree packages.
  nixpkgs.config.allowUnfree = true;

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  system.stateVersion = "26.05";
}
