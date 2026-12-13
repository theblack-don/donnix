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
nixos-rebuild build --flake .#nixtop
nix store diff-closures /run/current-system ./result
nixos-rebuild dry-activate --flake .#nixtop
```

Review the closure diff for unexpected removals before activating. `dry-activate`
must complete without eval errors.

- `nix flake lock` may pick up a newer `luciole` (`ref=cachix` moved from
  1.0.0 to 1.1.0 since dcli's last lock). If the build fails, inspect that
  input first.
- The local `punktfunk` input is a git URL, so **uncommitted** changes in
  `~/Projects/punktfunk` are ignored. To test a dirty tree:

  ```bash
  nixos-rebuild build --flake .#nixtop \
    --override-input punktfunk path:/home/don/Projects/punktfunk
  ```

  `--override-input` is per-invocation; it does not rewrite `flake.lock`.
- `nixpkgs-unstable` is imported only for the scx-loader module/package. The
  pinned `outPath` import in `modules/desktop.nix` is intentional.

## Phase 2 — switch

```bash
sudo nixos-rebuild switch --flake /home/don/donnix#nixtop
```

If root evaluation of the local `punktfunk` input fails with a git
"dubious ownership" error, use `nixos-rebuild switch --flake
/home/don/donnix#nixtop --sudo` (builds as your user, then activates), or add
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
`ghc`, `herdr-core`, and other ad-hoc elements are untouched.

The expected element set is exactly the manifest at
`profile/hosts/nixtop.nix`: 37 elements at the time of writing, plus the
pre-existing ad-hoc `ghc` and `herdr-core`. On nixnix the set is
`profile/hosts/nixnix.nix` (prune on, TODOs unresolved); see
[../hosts/nixnix/README.md](../hosts/nixnix/README.md).

If the add fails after the legacy removal, restore the previous generation:

```bash
nix profile rollback --profile ~/.local/state/nix/profiles/profile
```

`ds update` detects legacy elements too, so a plain `ds sync` is enough. See
[PROFILE.md](PROFILE.md#automatic-migration).

## Adding nixnix (placeholder)

`hosts/nixnix/` is a scaffold, not a working host. Its
`hardware-configuration.nix` throws on purpose, so `nixnix` cannot be evaluated
or switched — `nix flake check` and `ds --host nixnix build` fail until it is
replaced with the real file from `nixnix:/etc/nixos/hardware-configuration.nix`.

The rest of the setup is a checklist: [../hosts/nixnix/README.md](../hosts/nixnix/README.md).
From nixtop you can still run `ds --host nixnix build` after checkout; switch
commands must run on nixnix (or pass `--force`).

## Everyday builds after cutover

Once the cutover is done, the raw `nixos-rebuild` commands above stay the
reference, but `ds` wraps the common paths (see [COMMANDS.md](COMMANDS.md)):

```bash
ds build      # nixos-rebuild build --flake ~/donnix#nixtop
ds switch     # nixos-rebuild switch --flake ~/donnix#nixtop --sudo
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
- `systemctl list-units 'scx*'` — scheduler service running.
- `nix config show | grep -E 'substituters|trusted-public-keys'` — unom.io and
  the noctalia/umbriel caches are active.
- `tailscale status` — logged in.
- Test a session: KineticWE Dev, luciole, Umbriel; check file pickers.

## Package workflow (imperative profile)

Declared packages live in `profile/hosts/<host>.nix` and are synced with `ds`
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
- Bare `nixpkgs#name` goes through the global registry (currently the system
  26.05 nixpkgs). Declared bare names are different: `ds` expands them with
  the manifest's `nixpkgs/nixos-unstable` prefix. Check with
  `nix registry list | grep nixpkgs`.
- Local wrapper: `path:/home/don/Projects/kwepaperpicker/nix#quickshell`.

## Flatpak

Discord is installed as a **system-scope** Flatpak. `services.flatpak.enable`
only enables the daemon; the app is not declared here. Manage it manually:

```bash
flatpak list --columns=application,scope
flatpak install --system flathub com.discordapp.Discord
flatpak update --system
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
throw "This host is managed by /home/don/donnix. Use: sudo nixos-rebuild switch --flake /home/don/donnix#nixtop"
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
