{ config, lib, pkgs, ... }:

let
  cfg = config.my.compositors.hyprland;
  home = config.users.users.don.home;

  monitorPlaceholder = "-- @MONITORS@";
  monitorBlocks = {
    auto = ''hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1" })'';
    nixnix = lib.concatStringsSep "\n" [
      ''hl.monitor({ output = "DP-1", mode = "3440x1440@144.001", position = "1920x1420", scale = "1" })''
      ''hl.monitor({ output = "DP-2", mode = "3440x1440@144.001", position = "5360x1426", scale = "1" })''
      ''hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "4999x346", scale = "1" })''
    ];
  };
  generatedConfig = pkgs.writeText "hyprland.lua" (
    lib.replaceStrings
      [ monitorPlaceholder ]
      [ monitorBlocks.${config.my.compositors.monitorLayout} ]
      (builtins.readFile ./dotfiles/hypr/hyprland.lua)
  );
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
      "L+ ${home}/.config/hypr/hyprland.lua 0644 don users - ${generatedConfig}"
    ];
  };
}
