# Compositors

Per-host Wayland compositor modules for **Hyprland**, **Niri**, and
**MangoWM**, sharing static dotfiles and the existing Noctalia setup.

## Modules

- `common.nix` — shared portal/keyring/autostart plumbing when any compositor is enabled.
- `hyprland.nix` — `my.compositors.hyprland.enable`; Hyprland 0.55 Lua config + `xdg-desktop-portal-hyprland`.
- `niri.nix` — `my.compositors.niri.enable`; Niri 26.04 config + GNOME screencast portal + `xwayland-satellite`.
- `mango.nix` — `my.compositors.mango.enable`; Mango 0.18.5 from `nixpkgs-unstable` + wlr screencast portal.

All three default to disabled. `hosts/nixnix/configuration.nix` enables them;
`hosts/nixtop/configuration.nix` imports the modules with all three disabled.
The dotfiles are shared and encode the nixnix monitor/workspace layout
(DP-1 scrolling/card-suit workspaces, DP-2 card-suit workspaces, HDMI-A-1
dynamic), so enabling a compositor on either host uses the same layout.

## Dotfiles

Plain files in `dotfiles/` are installed as symlinks into the user's home by
`systemd.tmpfiles.rules` (`d` + `L+`):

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
- XDG portals:
  - Hyprland: default `hyprland;gtk`, FileChooser `luciole;gtk`.
  - Niri: default `gnome;gtk` (GNOME screencast), FileChooser `luciole;gtk`.
  - Mango: default `gtk`, ScreenCast/Screenshot `wlr`, Secret `gnome-keyring`,
    Inhibit `gtk`, FileChooser `luciole;gtk`; wlr screencast chooser uses `slurp`.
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
- **Mango** workspaces are tags numbered 1-9 per monitor; Noctalia shows the
  tag numbers rather than the Umbriel suit names (known Noctalia Mango
  limitation). Minimize maps to `minimized` (scratchpad), pin maps to
  `toggleglobal`, and `Super+Ctrl+Space`/`Super+Ctrl+Shift+Space` map to
  `toggle_scratchpad`/`tag_special_tag` (`Super+Tab` scratchpad-focus-next
  omitted). Show desktop, shortcut inhibition, zoom and `Super+Alt+U` are
  omitted; `Super+C`/`Super+E` map to `groupjoin`/`groupleave`. Mango config
  requires 0.18.5 (`nixpkgs-unstable`) for the `MANGO_INSTANCE_SIGNATURE` IPC
  used by Noctalia 5.7.
