{ config, lib, pkgs, ... }:

let
  cfg = config.my.compositors.niri;
  home = config.users.users.don.home;

  monitorPlaceholder = "// @MONITORS@";
  monitorBlocks = {
    auto = "";
    nixnix = lib.concatStringsSep "\n" [
      ''output "DP-1" {''
      ''    mode "3440x1440@144.001"''
      ''    scale 1''
      ''    position x=1920 y=1420''
      ''}''
      ""
      ''output "DP-2" {''
      ''    mode "3440x1440@144.001"''
      ''    scale 1''
      ''    position x=5360 y=1426''
      ''}''
      ""
      ''output "HDMI-A-1" {''
      ''    scale 1''
      ''    position x=4999 y=346''
      ''}''
    ];
  };
  generatedConfig = pkgs.writeText "niri-config.kdl" (
    lib.replaceStrings
      [ monitorPlaceholder ]
      [ monitorBlocks.${config.my.compositors.monitorLayout} ]
      (builtins.readFile ./dotfiles/niri/config.kdl)
  );

  niriWorkspaceSwitch = pkgs.writeShellApplication {
    name = "niri-workspace-switch";
    runtimeInputs = [
      pkgs.jq
      config.programs.niri.package
    ];
    text = ''
      if [ "$#" -ne 2 ]; then
        echo "usage: niri-workspace-switch <focus|move> <slot>" >&2
        exit 2
      fi

      action=$1
      slot=$2

      case "$action" in
        focus) workspace_action="focus-workspace" ;;
        move) workspace_action="move-window-to-workspace" ;;
        *)
          echo "unknown action: $action" >&2
          exit 2
          ;;
      esac

      workspace_name=""
      case "$slot" in
        [1-6])
          output=$(niri msg -j workspaces | jq -r 'first(.[] | select(.is_focused) | .output) // empty')
          case "$output" in
            DP-1)
              case "$slot" in
                1) workspace_name="♛" ;;
                2) workspace_name="♦" ;;
                3) workspace_name="♠" ;;
                4) workspace_name="♣" ;;
                5) workspace_name="♥" ;;
                6) workspace_name="♚" ;;
              esac
              ;;
            DP-2)
              case "$slot" in
                1) workspace_name="♛²" ;;
                2) workspace_name="♦²" ;;
                3) workspace_name="♠²" ;;
                4) workspace_name="♣²" ;;
                5) workspace_name="♥²" ;;
                6) workspace_name="♚²" ;;
              esac
              ;;
          esac
          ;;
      esac

      if [ -n "$workspace_name" ]; then
        niri msg action "$workspace_action" "$workspace_name"
      else
        niri msg action "$workspace_action" "$slot"
      fi
    '';
  };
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
    environment.systemPackages = [
      pkgs.xwayland-satellite
      niriWorkspaceSwitch
    ];

    xdg.portal = {
      extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
      config.niri = {
        default = [
          "gnome"
          "gtk"
        ];
        "org.freedesktop.impl.portal.FileChooser" = lib.mkForce [
          "luciole"
          "gtk"
        ];
      };
    };

    systemd.tmpfiles.rules = [
      "d ${home}/.config/niri 0755 don users -"
      "L+ ${home}/.config/niri/config.kdl 0644 don users - ${generatedConfig}"
    ];
  };
}
