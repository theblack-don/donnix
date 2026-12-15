{ config, lib, ... }:

let
  cfg = config.my.compositors.hyprland;
  home = config.users.users.don.home;
in
{
  options.my.compositors.hyprland.enable =
    lib.mkEnableOption "the Hyprland Wayland compositor session";

  config = lib.mkIf cfg.enable {
    programs.hyprland.enable = true;

    xdg.portal.config.hyprland = {
      default = [
        "hyprland"
        "gtk"
      ];
      "org.freedesktop.impl.portal.FileChooser" = [
        "luciole"
        "gtk"
      ];
    };

    systemd.tmpfiles.rules = [
      "d ${home}/.config/hypr 0755 don users -"
      "L+ ${home}/.config/hypr/hyprland.lua 0644 don users - ${./dotfiles/hypr/hyprland.lua}"
    ];
  };
}
