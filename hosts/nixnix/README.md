# nixnix host

Live NixOS host built from `~/donnix#nixnix`. Ports the dcli nixnix config;
most dotfiles remain dcli-managed symlinks, while compositor dotfiles live in
`modules/compositors/dotfiles/`.

## Hardware

- `hardware-configuration.nix` is copied from
  `/etc/nixos/hardware-configuration.nix`; filesystems and UUIDs are unchanged,
  and only the CPU microcode setting was updated for the Intel host
  hardware. Do not regenerate it.
- Intel CPU: Intel microcode, `boot.kernelModules = [ "kvm-intel" ]`.
- `hardware.uinput.enable = true` for virtual gamepad/keyboard/mouse output.

## System config

- AMD-only graphics: Radeon at PCI 0000:03:00.0, no NVIDIA. The hybrid
  AMD/NVIDIA PRIME config now lives in `hosts/nixnixlinux/configuration.nix`.
- Steam with Millennium from `nixpkgs-unstable` (pinned 177d054...).
- DMS from `github:duxlabs-dev/dux-shell/stable`; installed only,
  `systemd.enable = false` (no autostart).
- Shared modules cover fish, AppImage, ydotool, udev rules, flatpak, luciole,
  punktfunk client, podman, tailscale, tuned, scx-loader, and the rest of the
  dcli nixnix system config.
- Hyprland, Niri and MangoWM are enabled via `my.compositors.*` (sessions
  share the Umbriel monitors/workspaces/keybinds/Noctalia setup and XDG
  portal routing; see
  [modules/compositors/README.md](../../modules/compositors/README.md) for
  known deviations). Mango uses 0.18.5 from `nixpkgs-unstable`.

## Profile

- `profile.nix` declares 46 packages with `prune = true`, using
  `nixpkgs/nixpkgs-unstable` for bare names.
- Local checkouts needed: `kwepaperpicker`, `gyro4u`, `umbriel-settings`,
  `dcli-bootc`, `kwelix`, `kineticwe`, and `firebot-nix` (plus `punktfunk`
  for the flake input).
- Flatpaks (Discord, OBS) are user-scope and are not declared here.

## Build and switch

```bash
cd ~/donnix
git add -A        # the path flake only sees tracked files
ds build
nix store diff-closures /run/current-system ./result
ds switch
```

From nixnixlinux only the build is allowed: `ds --host nixnix build`. Switch and
profile commands must run on nixnix (or pass `--force` deliberately).

After switching, sync the profile:

```bash
ds sync --dry-run
ds sync
ds list
```

## Notes

- Compositor dotfiles (`~/.config/{hypr,niri,mango}`) are now repo symlinks
  managed by `modules/compositors`; back up `~/.config/mango` before switching.
  Other dotfiles stay dcli symlinks (`~/.config/dcli/modules/nixnix-dots/`).
  Do not run `dcli sync` or delete `~/.config/dcli`; dcli would rewrite
  `~/.config/dcli/nixos/` and switch from the old module.
- The flake pins `punktfunk` at `main`; the live dcli config used
  `feat/host-kineticwe`. Check the client behavior after switching.
- `packages.txt` is a reference-only record of the dcli list, not synced.
- One-time profile reconciliation after the prefix change is in
  [../../docs/MIGRATION.md](../../docs/MIGRATION.md#nixnix-cutover).
