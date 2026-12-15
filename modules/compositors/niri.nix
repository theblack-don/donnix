{ config, lib, pkgs, ... }:

let
  cfg = config.my.compositors.niri;
  home = config.users.users.don.home;
in
{
  options.my.compositors.niri.enable =
    lib.mkEnableOption "the Niri Wayland compositor session";

  config = lib.mkIf cfg.enable {
    programs.niri = {
      enable = true;
      # File choosing is routed to Luciole through the portal below.
      useNautilus = false;
    };

    # Niri spawns xwayland-satellite on demand for X11 clients.
    environment.systemPackages = [ pkgs.xwayland-satellite ];

    xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" =
      lib.mkForce [
        "luciole"
        "gtk"
      ];

    systemd.tmpfiles.rules = [
      "d ${home}/.config/niri 0755 don users -"
      "L+ ${home}/.config/niri/config.kdl 0644 don users - ${./dotfiles/niri/config.kdl}"
    ];
  };
}
