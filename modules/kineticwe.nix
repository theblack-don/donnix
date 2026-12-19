{ pkgs, lib, ... }:

let
  # Mirrors the current state of ~/.local/state/kineticwe markers. Change these
  # by hand when switching install modes; there is no runtime probing.
  devEnabled = true;
  profileEnabled = false;
  greeterEnabled = true;
in
{
  # Shared ccache for incremental KineticWE builds.
  programs.ccache.enable = true;
  nix.settings.extra-sandbox-paths = [ "/var/cache/ccache" ];

  # KDE portal backend; KineticWE's kwe backend comes from the profile.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.kdePackages.xdg-desktop-portal-kde ];
    config.common.default = [ "kde" ];
    config.kineticwe.default = [ "kwe" ];
  };

  # Unset NIX_XDG_DESKTOP_PORTAL_DIR so the profile's kwe.portal is found.
  systemd.user.services.xdg-desktop-portal = {
    # Keep the packaged unit; only add the env override.
    overrideStrategy = "asDropin";
    serviceConfig.UnsetEnvironment = [ "NIX_XDG_DESKTOP_PORTAL_DIR" ];
  };

  # Wayland session launcher comes from the dedicated kinetic profile, so
  # the hook keeps it updated outside the default profile.
  environment.pathsToLink = [ "/share/wayland-sessions" ];
  environment.systemPackages =
    lib.optionals profileEnabled [
      (pkgs.writeTextDir "share/wayland-sessions/kineticwe.desktop" ''
        [Desktop Entry]
        Name=KineticWE
        Comment=KineticWE dev build from the local checkout
        Exec=/home/don/.local/state/kineticwe/profile/bin/start-kineticwe
        Type=Application
        DesktopNames=KDE
      '')
    ]
    # Dev mode (KWE_INSTALL_MODE=dev): incremental build under
    # ~/.local/state/kineticwe/dev, exposed as a separate session.
    ++ lib.optionals devEnabled [
      (pkgs.writeTextDir "share/wayland-sessions/kineticwe-dev.desktop" ''
        [Desktop Entry]
        Name=KineticWE Dev
        Comment=Incremental KineticWE build from the local checkout
        Exec=/home/don/.local/state/kineticwe/dev/bin/start-kineticwe-dev
        Type=Application
        DesktopNames=KineticWE
      '')
    ];

  # Greetd/Noctalia greeter.
  services.displayManager.noctalia-greeter = lib.mkIf greeterEnabled {
    enable = true;
  };
  services.greetd.settings.default_session.user =
    lib.mkIf greeterEnabled "greeter";
  users.groups.greeter = lib.mkIf greeterEnabled { };
  users.users.greeter = lib.mkIf greeterEnabled {
    isSystemUser = true;
    group = "greeter";
    home = "/var/lib/noctalia-greeter";
    extraGroups = [ "video" "input" ];
  };
}
