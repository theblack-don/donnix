{ config, lib, ... }:

let
  anyEnabled =
    config.my.compositors.hyprland.enable
    || config.my.compositors.niri.enable
    || config.my.compositors.mango.enable;
in
{
  options.my.compositors.monitorLayout = lib.mkOption {
    type = lib.types.enum [ "auto" "nixnix" ];
    default = "auto";
    description = ''
      Monitor layout block generated into the shared compositor configs.
      "auto" uses preferred modes and automatic placement; "nixnix" uses the
      explicit nixnix monitor positions and modes.
    '';
  };

  config = lib.mkIf anyEnabled {
    xdg.portal.enable = true;

    # Shared portal/credential support; these are also enabled by modules/desktop.nix.
    programs.luciole.enable = true;
    services.gnome.gnome-keyring.enable = true;
    services.xserver.desktopManager.runXdgAutostartIfNone = true;
  };
}
