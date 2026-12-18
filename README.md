# donnix

Flake-based NixOS configuration for **nixnixlinux** and **nixnix** (x86_64-linux).
Replaces dcli's system and package management; dotfiles remain on the old dcli
layout for now.

- Hosts: both live. Each host has a real `hardware-configuration.nix` copied
  from `/etc/nixos` (do not regenerate); nixnix notes are in
  [hosts/nixnix/README.md](hosts/nixnix/README.md).
- System packages: `hosts/<host>/packages.nix` (declarative).
- User packages: declared per host in `hosts/<host>/profile.nix` and synced by
  `ds`, with **one normal profile element per declared package**; see
  [docs/PROFILE.md](docs/PROFILE.md). Ad-hoc `nix profile add` elements still
  work and are left alone. There is no profile flake or lock file; `ds`
  fingerprints each source's own lock in state.
- Dotfiles: still symlinked from `~/.config/dcli/modules/{nixtop,nixnix}-dots/`;
  migration is deferred. Compositor dotfiles (`hypr`, `niri`, `mango`) are
  repo-managed plain files installed by `modules/compositors`.

## Layout

```text
flake.nix                     inputs + nixosConfigurations.nixnixlinux/nixnix
hosts/nixnixlinux/
  configuration.nix           host entry module (boot, identity, locale)
  hardware-configuration.nix  copied from /etc/nixos (do not regenerate)
  packages.nix                environment.systemPackages
  packages.txt                historical dcli reference list
  profile.nix                 declared user installables for nixnixlinux (edit, then ds)
hosts/nixnix/
  configuration.nix           host entry module (Intel CPU + AMD GPU, Steam, DMS)
  hardware-configuration.nix  copied from /etc/nixos (do not regenerate)
  packages.nix                environment.systemPackages
  packages.txt                historical dcli reference list
  README.md                   host notes and cutover status
  profile.nix                 declared user installables for nixnix (46, prune = true)
scripts/ds                    `ds`: sync profile packages, build/switch system, upgrade
scripts/ds_profile.py         profile logic: manifest, state, resolve, add/prune
modules/
  base.nix                    fish, appimage, udev, pipewire, NetworkManager, nix settings
  desktop.nix                 luciole, punktfunk, flatpak, podman, tailscale, scx-loader
  kineticwe.nix               KineticWE sessions + noctalia greeter
  umbriel.nix                 Umbriel compositor + portal routing
  noc-x.nix                   Noc-X package, bspwm session, sxhkd keybinds
  compositors/                Hyprland, Niri, MangoWM modules + static dotfiles
  gaming.nix                  Steam + Millennium, GameMode, nested gamescope Big Picture
scripts/kineticwe/            copied dcli module scripts (manual use, see docs)
docs/
  COMMANDS.md                 every ds command: profile, system, upgrade, rollback
  MIGRATION.md                step-by-step cutover runbook
  PROFILE.md                  declared profile packages, state, prune, migration
```

## First build

`~/donnix` is a symlink to the checkout at `/home/don/Projects/donnix`;
either path works in flake refs. Follow [docs/MIGRATION.md](docs/MIGRATION.md)
in full. Short version:

```bash
cd ~/donnix
git init && git add -A        # flakes only see tracked files
nix flake lock
git add flake.lock            # untracked files are invisible to the flake
nixos-rebuild build --flake .#nixnixlinux
nix store diff-closures /run/current-system ./result
nixos-rebuild dry-activate --flake .#nixnixlinux
sudo nixos-rebuild switch --flake /home/don/donnix#nixnixlinux
```

## Daily use

```bash
# rebuild after editing
sudo nixos-rebuild switch --flake /home/don/donnix#nixnixlinux
ds switch                     # same thing, shorter

# build and inspect without activating
ds build                      # ./result in ~/donnix
ds dry                        # dry-build + dry-activate

# build the other host from here
ds --host nixnix build

# update every input, then rebuild
nix flake update
sudo nixos-rebuild switch --flake /home/don/donnix#nixnixlinux
ds upgrade                    # system lock, system build, profile update, switch

# update one input only
nix flake update nixpkgs

# sync declared user-profile packages
ds                            # install missing declarations, refresh moved sources
ds sync --frozen              # repair only; skip the latest check
ds update                     # upgrade managed elements (also moves local path: sources)

# where things stand
ds status

# undo the last switch
sudo nixos-rebuild switch --rollback
ds rollback system
```

## Profile packages

User packages come in two flavours:

- **Declared** — listed in `hosts/<host>/profile.nix` and synced by `ds` as one
  element per package. Bare names mean `nixpkgs/nixpkgs-unstable#<name>`; a
  literal `nixpkgs#<name>` follows the global registry (`nix registry list`;
  use `nixpkgs/nixos-26.05#<name>` for system-release packages). Every unpinned
  declaration follows its source on `ds sync`; pin one with `?rev=<sha>`, a
  40-hex commit in the flake path, `?narHash=`/`tarball:`, or a pinned
  `nixpkgs =` prefix. Branch names (`nixpkgs-unstable`, `nixos-26.05`) are not
  pins. Local `path:`/`git+file:` sources only move on `ds update`.
- **Ad-hoc** — added directly with `nix profile add`; `ds` never removes or
  upgrades them.

```bash
ds sync            # install missing declarations, refresh moved sources, prune per manifest
ds sync --dry-run  # resolve and report; never writes the profile
ds sync --frozen   # repair only: skip the latest check for unpinned elements
ds sync --prune    # force prune; --no-prune keeps extras as ad-hoc
ds sync --rebuild-state
ds update          # upgrade every managed element (moves local path: sources)
ds update helix    # upgrade selected element/installable
ds list            # declared vs installed elements, plus ad-hoc elements
nix profile add nixpkgs#somepkg        # ad-hoc, left alone by ds
nix profile remove <element-name>
```

Each host's manifest also sets `allowUnfree` and `prune` (nixnixlinux: `false`,
nixnix: `true`). A legacy `<host>-env` or `don-env` element is migrated
automatically on the first `ds sync`/`ds update`; other ad-hoc elements such as
`ghc` are left in place (`herdr-core` is now declared on nixnix).

The same script drives the system: `ds build`, `ds switch`, `ds upgrade`,
`ds status`, and `ds rollback system|profile`. Full command table, sudo usage,
and rollback caveats: [docs/COMMANDS.md](docs/COMMANDS.md). Use
`--host nixnix` to target the other machine; anything except `build` must run on
that host (or pass `--force`).

To promote an ad-hoc package, add its exact installable to
`hosts/<host>/profile.nix` and run `ds sync` — the element has a declared name,
so sync replaces it in place from the declared source (it prints
`replacing '<name>'`). Adoption, state, and prune details are in
[docs/PROFILE.md](docs/PROFILE.md).

`nix profile remove`/`upgrade` expect element names from `nix profile list`,
not package names; Nix 2.34 has no `--name` flag, so check the list after
adding.

## Warnings

- **Do not run `dcli sync`.** It would regenerate `~/.config/dcli/nixos/` and
  run `nixos-rebuild switch` from the old module.
- Most dotfiles are unchanged and still dcli-managed symlinks. Compositor
  dotfiles under `~/.config/{hypr,niri,mango}` are symlinks into
  `modules/compositors/dotfiles/` (see
  [modules/compositors/README.md](modules/compositors/README.md)).
  Back up `~/.config/mango` before the first switch.
- `/etc/nixos` is untouched for now. Retiring it is a later, separate step.
- The local `punktfunk` input is dirty-tree aware only with
  `--override-input punktfunk path:/home/don/Projects/punktfunk`.
- Flatpak apps (Discord, OBS) are user-scope; manage them with `flatpak --user`.

## Next

- `docs/COMMANDS.md` — every `ds` command, underlying commands, sudo, rollback.
- `docs/MIGRATION.md` — cutover, verification, rollback, kineticwe script notes.
- `docs/PROFILE.md` — manifests, per-package elements, adoption, state, prune.
