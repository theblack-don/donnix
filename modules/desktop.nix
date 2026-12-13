{ pkgs, inputs, ... }:

let
  unstablePkgs = inputs.nixpkgs-unstable.legacyPackages.${pkgs.system};
in
{
  imports = [
    # scx-loader is not in nixos-26.05; import the pinned unstable module.
    (inputs.nixpkgs-unstable.outPath + "/nixos/modules/services/scheduling/scx-loader.nix")
  ];

  services.flatpak.enable = true;
  services.gvfs.enable = true;
  programs.luciole.enable = true;

  # D-Bus dconf service: GTK4 reads icon/theme settings through GSettings.
  programs.dconf.enable = true;

  # Register Adwaita Sans/Mono with fontconfig (systemPackages alone is not scanned).
  fonts.packages = [ pkgs.adwaita-fonts ];

  # Native Punktfunk client (replaces the Flatpak).
  services.punktfunk.client = {
    enable = true;
    openFirewall = true;
  };

  fonts.fontconfig.enable = true;

  services.gnome.gnome-keyring.enable = true;

  virtualisation.podman = {
    enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  services.fwupd.enable = true;

  # Tailscale VPN (installs tailscaled; no package entry needed).
  services.tailscale.enable = true;
  services.tailscale.openFirewall = true;

  # TuneD provides the PPD-compatible power profile interface.
  services.power-profiles-daemon.enable = false;
  services.upower.enable = true;
  services.tuned = {
    enable = true;
    ppdSupport = true;
  };

  # Scheduler services (scx-loader from nixpkgs-unstable).
  services.scx-loader = {
    enable = true;
    package = unstablePkgs.scx-loader;
    schedsPackages = [ unstablePkgs.scx.full ];
    config.default_sched = "scx_bpfland";
  };
}
