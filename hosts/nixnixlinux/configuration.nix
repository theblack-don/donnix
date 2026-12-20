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
    ../../modules/compositors
    ../../modules/gaming.nix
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

  # /dev/uhid for gyro4u's virtual DualSense; uaccess grants the active user.
  services.udev.packages = [
    (pkgs.writeTextDir "etc/udev/rules.d/70-gyro4u-uhid.rules"
      "KERNEL==\"uhid\", SUBSYSTEM==\"misc\", MODE=\"0660\", GROUP=\"input\", TAG+=\"uaccess\"\n")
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

  networking.hostName = "nixnixlinux";

  # USB ethernet sharing: NM "shared" mode runs DHCP/DNS on this link.
  networking.networkmanager.ensureProfiles.profiles.usbshare = {
    connection = {
      id = "USB network share";
      uuid = "67fc4cf9-f4f6-4bf8-8544-c2e3cf105403";
      type = "ethernet";
      "interface-name" = "enp52s0f4u2u1";
      autoconnect = true;
    };
    ipv4.method = "shared";
    ipv6.method = "link-local";
  };

  # Allow DHCP/DNS to the shared link and forwarding to the internet.
  networking.firewall.interfaces.enp52s0f4u2u1 = {
    allowedUDPPorts = [ 53 67 ];
    allowedTCPPorts = [ 53 ];
  };
  boot.kernel.sysctl."net.ipv4.ip_forward" = 1;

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
