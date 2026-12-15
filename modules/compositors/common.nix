{ config, lib, ... }:

let
  anyEnabled =
    config.my.compositors.hyprland.enable
    || config.my.compositors.niri.enable
    || config.my.compositors.mango.enable;
in
{
  config = lib.mkIf anyEnabled {
    xdg.portal.enable = true;

    # Shared portal/credential support; these are also enabled by modules/desktop.nix.
    programs.luciole.enable = true;
    services.gnome.gnome-keyring.enable = true;
    services.xserver.desktopManager.runXdgAutostartIfNone = true;
  };
}
