# Migration runbook — dcli-managed system → donnix

This flake replaces dcli's **system and package** management. Dotfiles are not
part of this migration.

> [!WARNING]
> Do **not** run `dcli sync` (or any `dcli` command that converges state) once
> you switch to this flake. dcli would rewrite `~/.config/dcli/nixos/` and run
> `nixos-rebuild switch` from the old generated module, undoing this migration.
> Dotfiles stay where they are and are untouched.

## Phase 0 — initialize the repo (user runs)

Flakes only see files tracked by git once the directory is a git repo.

```bash
cd ~/donnix
git init
git add -A          # required: untracked files are invisible to the flake
git status          # confirm nothing unexpected is staged
# optional: git commit -m "Initial donnix scaffold"
```

## Phase 1 — lock and build without activating

```bash
cd ~/donnix
nix flake lock
git add flake.lock        # untracked files are invisible to the flake
nixos-rebuild build --flake .#nixnixlinux
nix store diff-closures /run/current-system ./result
nixos-rebuild dry-activate --flake .#nixnixlinux
```

Review the closure diff for unexpected removals before activating. `dry-activate`
must complete without eval errors.

- `nix flake lock` may pick up a newer `luciole` (`ref=cachix` moved from
  1.0.0 to 1.1.0 since dcli's last lock). If the build fails, inspect that
  input first.
- The local `punktfunk` input is a git URL, so **uncommitted** changes in
  `~/Projects/punktfunk` are ignored. To test a dirty tree:

  ```bash
  nixos-rebuild build --flake .#nixnixlinux \
    --override-input punktfunk path:/home/don/Projects/punktfunk
  ```

  `--override-input` is per-invocation; it does not rewrite `flake.lock`.
- `nixpkgs-unstable` supplies the scx-loader module/package and the
  Steam/Millennium package. The pinned `outPath` imports are intentional.

## Phase 2 — switch

```bash
sudo nixos-rebuild switch --flake /home/don/donnix#nixnixlinux
```

If root evaluation of the local `punktfunk` input fails with a git
"dubious ownership" error, use `nixos-rebuild switch --flake
/home/don/donnix#nixnixlinux --sudo` (builds as your user, then activates), or add
the repo to root's `safe.directory`.

Rollback if anything is wrong:

```bash
sudo nixos-rebuild switch --rollback
```

## Profile migration (automatic)

The **user profile** moves from the single legacy element (`nixtop-env`,
`nixnix-env`, and the `don-env` alias) to **one normal element per declared
package**. This changes profile elements, not the system, and is reversible
with `nix profile rollback`.

Run the dry run first, then the real migration:

```bash
~/donnix/scripts/ds sync --dry-run   # prints: would migrate <legacy> -> N elements
~/donnix/scripts/ds sync             # performs it
~/donnix/scripts/ds list             # confirm elements and ad-hoc leftovers
```

`ds` resolves every declared installable first (a build failure changes
nothing), removes the legacy element(s), adds all declarations in one
`nix profile add`, and writes state mapping each declaration to its element.
`ghc` and other ad-hoc elements are untouched.

The expected element set is exactly the manifest at
`hosts/nixnixlinux/profile.nix`: 37 elements at the time of writing, plus the
pre-existing ad-hoc `ghc`. On nixnix the set is 46 elements from
`hosts/nixnix/profile.nix` (prune on); see
[../hosts/nixnix/README.md](../hosts/nixnix/README.md).

If the add fails after the legacy removal, restore the previous generation:

```bash
nix profile rollback --profile ~/.local/state/nix/profiles/profile
```

`ds update` detects legacy elements too, so a plain `ds sync` is enough. See
[PROFILE.md](PROFILE.md#automatic-migration).

## nixnixlinux prefix change (nixpkgs-unstable)

The nixnixlinux manifest's bare-name prefix changed from
`nixpkgs/nixos-unstable` to `nixpkgs/nixpkgs-unstable`. Managed elements
installed under the old prefix still have
`originalUrl = flake:nixpkgs/nixos-unstable`, which no longer matches the
manifest. Reconcile once:

```bash
# 1. List elements still pointing at the old prefix.
nix profile list --json \
  | jq -r '.elements | to_entries[]
      | select(.value.originalUrl == "flake:nixpkgs/nixos-unstable") | .key'

# 2. Remove only those elements (pass the names from step 1).
nix profile remove <element>...

# 3. Move the remaining managed elements.
nix profile upgrade --all

# 4. Dry-run, inspect, then sync.
~/donnix/scripts/ds sync --dry-run
~/donnix/scripts/ds sync
```

`nix profile upgrade --all` re-resolves git inputs too, so upstream flakes
(`lgl-*`, helium, vm-curator) can move. If anything is wrong,
`nix profile rollback` (or `ds rollback profile`) restores the whole profile.

## nixnix cutover

`hosts/nixnix/` is live. `hardware-configuration.nix` is a verbatim copy of
`/etc/nixos/hardware-configuration.nix` (UUIDs unchanged; do not regenerate),
and `configuration.nix` ports the dcli module: Intel `kvm-intel`, uinput,
NVIDIA 620.85.02 open kernel modules, Steam with Millennium from
`nixpkgs-unstable`, and DMS from `github:duxlabs-dev/dux-shell/stable` with
systemd autostart disabled. Shared modules cover the rest.

Build and inspect on nixnix first:

```bash
cd ~/donnix
git add -A        # the path flake only sees tracked files
ds build
nix store diff-closures /run/current-system ./result
```

Then switch and sync the profile:

```bash
ds switch
ds sync --dry-run
ds sync
ds list
```

From nixnixlinux, only the build is allowed: `ds --host nixnix build`. Switch and
profile commands must run on nixnix (or pass `--force` deliberately).

nixnix's manifest declares 46 packages with `prune = true`, using
`nixpkgs/nixpkgs-unstable` for bare names. Existing dcli elements were
installed from `flake:nixpkgs`; `ds` adopts them when the resolved store paths
match and replaces the rest in place (it prints `replacing '<name>'`), so
sync repairs any leftover conflict instead of aborting.
Flatpaks (Discord, OBS) are user-scope and are not declared here.

## Everyday builds after cutover

Once the cutover is done, the raw `nixos-rebuild` commands above stay the
reference, but `ds` wraps the common paths (see [COMMANDS.md](COMMANDS.md)):

```bash
ds build      # nixos-rebuild build --flake ~/donnix#nixnixlinux
ds switch     # nixos-rebuild switch --flake ~/donnix#nixnixlinux --sudo
ds upgrade    # system lock update, system build, profile update, switch
```

## Verification checklist

- `systemctl --failed` — no unexpected failed units.
- `uname -r` — `linuxPackages_latest` kernel.
- `ls /run/current-system/sw/share/wayland-sessions/` — `kineticwe-dev.desktop`
  present (dev mode), plus greeter/compositor sessions.
- `systemctl status greetd` — greeter active; reboot to test the login screen.
- `nmcli device status` — NetworkManager manages the NIC.
- `systemctl --user status xdg-desktop-portal` — no `NIX_XDG_DESKTOP_PORTAL_DIR`
  in its environment (`systemctl --user show-environment`).
- `flatpak list` — Discord still installed.
- `nix profile list` — user apps still present.
- `nix profile list --json | jq '.elements | length'` — 37 declared elements on
  nixnixlinux, 46 on nixnix (plus ad-hoc elements).
- `systemctl list-units 'scx*'` — scheduler service running.
- `nix config show | grep -E 'substituters|trusted-public-keys'` — unom.io and
  the noctalia/umbriel caches are active.
- `tailscale status` — logged in.
- Test a session: KineticWE Dev, luciole, Umbriel; check file pickers.

On nixnix, additionally:

- `nvidia-smi` — driver 620.85.02 and the RTX 4070 are visible.
- `lsmod | grep kvm_intel` — the Intel KVM module is loaded.
- `ls -l /dev/uinput` — the uinput device exists.
- `command -v steam` and launch it — Steam with Millennium starts.
- `command -v dms` — DMS is installed; `systemctl --user status dms` should be
  inactive (no autostart).
- `flatpak list --app` — user-scope Flatpaks (Discord, OBS) are still present.

## Package workflow (imperative profile)

Declared packages live in `hosts/<host>/profile.nix` and are synced with `ds`
(see [PROFILE.md](PROFILE.md)). The commands below are for **ad-hoc** elements,
which `ds` leaves untouched. `hosts/<host>/packages.txt` is a reference record
only.

```bash
nix profile list                       # element names + store paths
nix profile add nixpkgs#somepkg
nix profile remove <element-name>
nix profile upgrade <element-name>
nix profile upgrade --all
```

Caveats:

- `remove`/`upgrade` take the **element name** shown by `nix profile list`,
  which is not always the package name (derived from the flake attr; suffixed
  when needed). Nix 2.34 has no `--name` flag; check the list after adding.
- `nix profile upgrade --all` re-resolves git inputs, so upstream flakes
  (`lgl-*`, helium, vm-curator) move to new revisions. That is intentional but
  worth doing deliberately.
- Bare `nixpkgs#name` follows the registry (check
  `nix registry list | grep nixpkgs`; use `nixpkgs/nixos-26.05#name` for
  system-release packages). Declared bare names are different: `ds` expands
  them with the manifest's `nixpkgs/nixpkgs-unstable` prefix.
- Local wrappers: `path:/home/don/Projects/kwepaperpicker#quickshell` on
  nixnix; nixnixlinux's manifest still points into that checkout's `nix/`
  subdirectory.

## Flatpak

Discord and OBS are **user-scope** Flatpaks (`~/.local/share/flatpak`).
`services.flatpak.enable` only enables the daemon; the apps are not declared
here. Manage them as your user:

```bash
flatpak list --app
flatpak install --user flathub com.discordapp.Discord com.obsproject.Studio
flatpak update --user
```

## Retiring `/etc/nixos` (only after the flake has been stable)

Do **not** do this during the first migration. Once several rebuilds have gone
well:

```bash
sudo cp /etc/nixos/configuration.nix /etc/nixos/configuration.nix.pre-donnix
sudo cp /etc/nixos/hardware-configuration.nix /etc/nixos/hardware-configuration.nix.pre-donnix
```

Then replace `/etc/nixos/configuration.nix` with a guard stub. `--flake`
rebuilds never read this file, so the only effect is to stop a bare
`nixos-rebuild switch` from silently building the old dcli config:

```nix
{ ... }:
throw "This host is managed by /home/don/donnix. Use: sudo nixos-rebuild switch --flake /home/don/donnix#nixnixlinux"
```

Keep `hardware-configuration.nix` as-is; the flake has its own identical copy.

## kineticwe scripts: dcli references

`scripts/kineticwe/` is a verbatim copy of the dcli module scripts (modes
preserved). They are **not** wired into the flake. Known dcli references:

- `install-kineticwe.sh:4` — comment: "Run by `dcli sync` as the invoking user".
- `install-kineticwe.sh:13`, `:226-227`, `:312` — comments describing dcli's
  default-profile ownership of `xdg-desktop-portal-kwe` and `dcli update`.
- `install-kineticwe.sh:135` — generated shim header says "dcli module".
- `install-kineticwe.sh:142` — non-NixOS shim uses
  `$HOME/.local/share/dcli/nix-gui-libs` (NixOS branch does not use it).
- `install-kineticwe.sh:341` — comment: `dcli sync` regenerates the module.
- `dev-build.sh:464` — log line suggests running `dcli sync` if the session is
  not listed.

No reference to `dcli-system.nix` or `dcli-inputs.nix`; the scripts run
standalone. Two behavioral notes:

- The scripts still work (they only touch per-user profiles/state and
  `~/.local`), but `ensure_default_portal` silently skips when the
  `xdg-desktop-portal-kwe` profile element is absent. Re-add it from
  `~/Projects/kineticwe` if the greeter/compositor needs the portal.
- The scripts create `~/.local/state/kineticwe/{greeter,profile,dev}-enabled`
  markers, but `modules/kineticwe.nix` now uses **hardcoded booleans**. After
  changing install mode, edit the booleans to match before rebuilding.
