{ config, inputs, lib, pkgs, ... }:

let
  cfg = config.my.compositors.mango;
  home = config.users.users.don.home;
  unstablePkgs = import inputs.nixpkgs-unstable.outPath {
    system = pkgs.stdenv.hostPlatform.system;
    config = pkgs.config // { allowUnfree = true; };
  };
in
{
  options.my.compositors.mango.enable =
    lib.mkEnableOption "the MangoWM Wayland compositor session";

  config = lib.mkIf cfg.enable {
    # Pinned 26.05 carries Mango 0.12.8; Noctalia's Mango IPC needs 0.18.5.
    programs.mangowc = {
      enable = true;
      package = unstablePkgs.mango;
    };

    # Provides mango-session.target for user services (portals, Noctalia).
    systemd.packages = [ unstablePkgs.mango ];

    programs.xwayland.enable = true;

    xdg.portal = {
      enable = true;

      wlr = {
        enable = true;
        settings.screencast = {
          chooser_type = "simple";
          chooser_cmd = "${pkgs.slurp}/bin/slurp -f 'Monitor: %o' -or";
          max_fps = 60;
        };
      };

      # The pinned module spells Screenshot with a capital S; add the real key.
      config.mango = {
        "org.freedesktop.impl.portal.Screenshot" = [ "wlr" ];
        "org.freedesktop.impl.portal.FileChooser" = [
          "luciole"
          "gtk"
        ];
      };
    };

    systemd.tmpfiles.rules = [
      "d ${home}/.config/mango 0755 don users -"
      "L+ ${home}/.config/mango/config.conf 0644 don users - ${./dotfiles/mango/config.conf}"
    ];

    environment.systemPackages = [ pkgs.slurp ];
  };
}
