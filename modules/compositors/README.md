# Compositors

Per-host Wayland compositor modules for **Hyprland**, **Niri**, and
**MangoWM**, sharing static dotfiles and the existing Noctalia setup.

## Modules

- `common.nix` — shared portal/keyring/autostart plumbing and `my.compositors.monitorLayout` when any compositor is enabled.
- `hyprland.nix` — `my.compositors.hyprland.enable`; Hyprland 0.55 Lua config + `xdg-desktop-portal-hyprland`.
- `niri.nix` — `my.compositors.niri.enable`; Niri 26.04 config + GNOME screencast portal + `xwayland-satellite` + `niri-workspace-switch`.
- `mango.nix` — `my.compositors.mango.enable`; Mango 0.18.5 from `nixpkgs-unstable` + wlr screencast portal.

All three default to disabled. `hosts/nixnix/configuration.nix` and
`hosts/nixnixlinux/configuration.nix` enable all three.
`my.compositors.monitorLayout` selects the generated monitor block:
`"nixnix"` (set by nixnix) keeps the explicit DP-1/DP-2/HDMI-A-1 modes and
positions; `"auto"` (default, used by nixnixlinux) uses preferred modes and
automatic placement with no hardcoded positions (Hyprland fallback
`preferred`/`auto`/scale 1, Niri with no output blocks, Mango with no
`monitor_rule` entries). The shared workspaces still follow the nixnix
DP-1 scrolling/card-suit, DP-2 card-suit, and HDMI-A-1 dynamic layout.

## Dotfiles

Plain files in `dotfiles/` are templates installed into the user's home by
`systemd.tmpfiles.rules` (`d` + `L+`). Each compositor module replaces its
`@MONITORS@` marker from `my.compositors.monitorLayout` and links the generated
Nix store file:

- `~/.config/hypr/hyprland.lua`
- `~/.config/niri/config.kdl`
- `~/.config/mango/config.conf`

Edit the repo files and switch/rebuild; the links point into the Nix store.
Back up existing `~/.config/mango` before the first switch (old 0.12.8 config
files are not used by the new `config.conf`). Existing `~/.config/hypr/` and
`~/.config/niri/` files are left in place; Hyprland prefers `hyprland.lua` over
`hyprland.conf`.

The Noctalia user config in `~/.config/noctalia/` is shared and untouched.
Hyprland and Niri include optional Noctalia color hooks (`noctalia.lua`,
`noctalia.kdl`) that tolerate a missing generated file; Mango includes
`source_optional=~/.config/mango/noctalia.conf` for its generated theme file.

## Shared behavior

- Autostart in all three: `noctalia`, `kwepaperpicker`, `vesktop`.
- Keybinds mirror the Umbriel binds (`~/.config/umbriel/config.toml` and
  `umbriel-settings.toml`), with the same Noctalia IPC commands, applications,
  window actions and media/brightness keys routed through Noctalia OSDs.
  `Super+Alt+U` (Umbriel Settings) is omitted on all three.
- Workspaces:
  - DP-1: `♛ ♦ ♠ ♣ ♥ ♚` under `Super+1..6`, unnamed dynamic slots `7..9`.
  - DP-2: `♛² ♦² ♠² ♣² ♥² ♚²` under `Super+1..6`, unnamed dynamic slots `7..9`.
  - HDMI-A-1: dynamic workspaces under `Super+1..9`.
  - `Super+Shift+1..9` moves the focused window and follows, matching Umbriel.
  - Niri: `Super+1..6` and `Super+Shift+1..6` spawn `niri-workspace-switch`,
    which reads `niri msg -j workspaces` to find the focused output and selects
    that output's named card-suit workspace; slots `7..9` and non-DP/HDMI
    outputs fall back to `focus-workspace N` / `move-window-to-workspace N`.
- Window rules: emoji picker floating 678x481; PiP titles floating;
  veadotube-mini floating 641x504 (Hyprland and Mango also target HDMI-A-1
  workspace/tag 6); Punktfunk opens on DP-1 slot 2 with scrolling
  width/proportion 1.0; herdr-app scrolls at 1.0; gamescope opens fullscreen.
- XDG portals:
  - Hyprland: default `hyprland;gtk`, FileChooser `luciole;gtk`.
  - Niri: default `gnome;gtk` (GNOME screencast), FileChooser `luciole;gtk`;
    GNOME and GTK portal packages are both in `extraPortals`.
  - Mango: explicit `mango` config with default `gtk`, ScreenCast/Screenshot
    `wlr`, Secret `gnome-keyring`, Inhibit `gtk`, FileChooser `luciole;gtk`;
    wlr screencast chooser uses `slurp`.
  - Explicit Niri/Mango desktop configs keep `kineticwe.nix`'s common `kde`
    default from shadowing their routing.
- Environment: cursor `Bibata-Modern-Ice`, size 24; US keyboard layout; NumLock on.

## Known limitations and deviations

- **Hyprland** has no built-in overview: `Super+X` and `Super+Alt+X` are omitted
  (use an overview plugin if needed). Minimize (`Super+A`), show desktop
  (`Super+P`), layout-master count/toggle (`Super+Shift+Space`, `Ctrl+Space`),
  extent cycling (`Alt+Space`), shortcut inhibition (`Super+Shift+Escape`),
  zoom and `Super+Alt+U` are omitted. `Super+C`/`Super+E` use Hyprland groups
  instead of columns; `Super+Ctrl+Space`/`Super+Ctrl+Shift+Space` use the
  special `scratchpad` workspace (`Super+Tab` scratchpad-focus-next omitted).
  Hyprland binds workspaces to global IDs per output (DP-1 `1-9`, DP-2
  `11-19`, HDMI-A-1 `21-29`).
- **Niri** has no minimize, pin, kill-window, scratchpad, show-desktop,
  master-count/layout-toggle or zoom actions; those Umbriel binds are omitted.
  `Super+C`/`Super+E` use column consume/expel; `Super+Shift+Up/Down` reorder
  windows in a column instead of swapping vertically. Niri uses named
  workspaces for the card-suit names plus its dynamic tail workspace.
  `open-on-workspace` only accepts named workspaces, so the veadotube-mini rule
  can target HDMI-A-1 but not a dynamic slot 6 by index.
- **Hyprland** uses dwindle by default, so the Punktfunk/herdr-app
  `scrolling_width` rules only take effect on scrolling-layout workspaces.
- **Mango** workspaces are tags numbered 1-9 per monitor; Noctalia shows the
  tag numbers rather than the Umbriel suit names (known Noctalia Mango
  limitation). Minimize maps to `minimized` (scratchpad), pin maps to
  `toggleglobal`, and `Super+Ctrl+Space`/`Super+Ctrl+Shift+Space` map to
  `toggle_scratchpad`/`tag_special_tag` (`Super+Tab` scratchpad-focus-next
  omitted). Show desktop, shortcut inhibition, zoom and `Super+Alt+U` are
  omitted; `Super+C`/`Super+E` map to `groupjoin`/`groupleave`. Mango config
  requires 0.18.5 (`nixpkgs-unstable`) for the `MANGO_INSTANCE_SIGNATURE` IPC
  used by Noctalia 5.7.
