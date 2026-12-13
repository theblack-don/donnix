{ ... }:

{
  programs.umbriel.enable = true;

  # kineticwe.nix sets a global portal default of kde (common), which
  # otherwise shadows the umbriel portal package's own config; route
  # FileChooser through luciole with gtk as fallback.
  xdg.portal.config.umbriel = {
    default = [ "umbriel" "gtk" ];
    "org.freedesktop.impl.portal.FileChooser" = [ "luciole" "gtk" ];
  };

  nix.settings = {
    extra-substituters = [ "https://umbriel.cachix.org" ];
    extra-trusted-public-keys = [
      "umbriel.cachix.org-1:JfNq/2yg2S6D6z4Z2dVSZrZlDPQTKtexB6GAVLD98nw="
    ];
  };
}
