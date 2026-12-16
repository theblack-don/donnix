{ pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./packages.nix
    ../../modules/base.nix
    ../../modules/desktop.nix
    ../../modules/kineticwe.nix
    ../../modules/umbriel.nix
    ../../modules/noc-x.nix
    # Compositors stay disabled here; shared dotfiles use the nixnix layout.
    ../../modules/compositors
    ../../modules/gaming.nix
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Use latest kernel.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # AMD-V needs firmware support; load kvm-amd explicitly (installer omitted it).
  boot.kernelModules = [ "kvm-amd" ];

  # AMD-only graphics (Ryzen 7 2700X, Radeon at PCI 0b:00.0); no NVIDIA.
  hardware.graphics.enable = true;

  networking.hostName = "nixnixlinux";

  # Punktfunk host for streaming this desktop.
  services.punktfunk.host = {
    enable = true;
    users = [ "don" ];
    gamestream = true;
    openFirewall = true;
    desktopSession = true;
    settings = { RUST_LOG = "info"; };
  };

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
