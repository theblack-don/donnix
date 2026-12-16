# Commands: `ds`

`ds` is the single entry point for the donnix config. It manages two separate
things with the same command:

- the **user profile** — declared packages installed as one normal element per
  package (`~/donnix/hosts/<host>/profile.nix`), and
- the **system** — the NixOS flake at `~/donnix#<host>`.

The default host is `DS_HOST`, then `--host`, then `hostname -s`. Each host has
its own system config (`hosts/<host>/`) and its own profile manifest
(`hosts/<host>/profile.nix`). There is no profile flake or profile lock.

System commands only use `sudo` for activation. Everything that builds, and all
profile commands, run as your user.

`ds` lives at `~/donnix/scripts/ds`; the profile logic is in
`~/donnix/scripts/ds_profile.py`. `ds` is symlinked to `~/.local/bin/ds`, and
`~/donnix` is a symlink to the checkout at `/home/don/Projects/donnix`.
`ds help`, `ds --help`, and `ds -h` all print usage.

## Hosts

| Option | Does |
| --- | --- |
| `--host HOST` | Target `HOST` instead of the local hostname |
| `DS_HOST=HOST ds ...` | Same, via environment (takes precedence over `--host`) |
| `--force` | Skip the local-host activation guard |

Everything except `build` is guarded: `ds switch --host nixnix` on nixnixlinux
refuses with an error instead of activating the wrong machine. `ds build
--host nixnix` is allowed, so one host can build the other. Profile commands
(`sync`/`update`/`list`/`status`) with `--profile` also skip the guard, which is
how the test-profile workflow runs cross-host. `--force` bypasses the guard
everywhere and is meant for deliberate remote activation.

Only the system lock (`~/donnix/flake.lock`) is shared by both hosts.
`ds upgrade` moves it; profile packages have no lock file of their own — `ds`
fingerprints each source's own lock in state instead.

## Profile (no sudo)

| Command | Does | Runs |
| --- | --- | --- |
| `ds`, `ds sync` | Install missing declared packages, refresh every unpinned element whose source moved; prune managed extras per manifest | `nix flake metadata`, `nix profile add`, `nix profile remove` |
| `ds sync --dry-run` | Resolve and report only; no profile write | `nix flake metadata`, `nix build --no-link` |
| `ds sync --frozen` | Repair only: skip the latest check for unpinned elements | `nix profile add`, `nix profile remove` |
| `ds sync --prune` | Force pruning of managed packages no longer declared | as `ds sync` |
| `ds sync --no-prune` | Keep those installed as ad-hoc | as `ds sync` |
| `ds sync --rebuild-state` | Discard `ds` state and rebuild it from the profile | `nix profile list` |
| `ds update [TARGET...]` | Upgrade managed elements; refresh selected stale refs first (default: all managed) | `nix profile upgrade`, `nix profile add`, `nix profile remove` |
| `ds update --dry-run` | Resolve targets and report store-path changes | `nix build --no-link` |
| `ds list` | Declared vs installed elements, plus ad-hoc elements | `nix profile list --json`, `nix eval` |
| `ds status` | Counts: declared, managed, pinned, missing, ad-hoc, legacy | `nix profile list --json`, `nix eval` |

Each declared installable is its own profile element. Bare names use the
manifest's `nixpkgs` prefix (`nixpkgs/nixpkgs-unstable` for both hosts); a
literal `nixpkgs#name` follows the global registry (`nix registry list`; use
`nixpkgs/nixos-26.05#name` for system-release packages).

`ds sync` brings every **unpinned** declaration to the latest resolution of that
declaration: it fingerprints each source's own lock and only rebuilds an element
whose lock moved. Branch prefixes (`nixpkgs/nixpkgs-unstable`,
`nixpkgs/nixos-26.05`) are not pins. A declaration is pinned by a `?rev=<sha>`
query, a 40-hex commit in the flake path (`github:o/r/<sha>#pkg`), a
`?narHash=`/`tarball:` ref, or a pinned `nixpkgs =` prefix. Pinned elements are
reinstalled only when broken, at the same pin. `ds update` re-resolves selected
targets the same way before upgrading. `--frozen` skips the latest check
entirely.

`path:` and `git+file:` declarations are local sources: `ds sync` rebuilds them
only when they are missing or their declared `ref` changed, so editing a local
project does not create a profile generation per run. Use `ds update` to move
them.

`--prune`/`--no-prune` override the manifest's `prune` value for one run.
`--yes` is only needed when `prune` would remove every managed element because
the manifest declares nothing.

A legacy `<host>-env` or `don-env` element is migrated automatically on
`sync`/`update`; `--dry-run` reports the migration instead. `ghc` and other
ad-hoc elements are never touched.

## System (sudo only for activation)

| Command | Does | Runs | sudo |
| --- | --- | --- | --- |
| `ds build` | Build the system, no activation | `nixos-rebuild build --flake ~/donnix#<host>` | no |
| `ds dry` | Dry-build, then dry-activate | `nixos-rebuild dry-build`, then `dry-activate` | activation step only |
| `ds test` | Activate temporarily; reverts on reboot | `nixos-rebuild test` | yes |
| `ds switch` | Build and activate now | `nixos-rebuild switch` | yes |
| `ds boot` | Build and set the next boot default | `nixos-rebuild boot` | yes |

When `nom` is installed, `ds` asks for sudo before piping `nixos-rebuild`
through it and keeps the credential alive during the build, so activation does
not stall on a hidden password prompt.

`--refresh` is accepted by `build`, `dry`, `test`, `switch`, `boot`, and
`upgrade`; it is rejected for `sync`/`update`/`list`/`status`/`rollback`. It is
passed as `nixos-rebuild --refresh` (and as `nix flake update --refresh` during
`ds upgrade`) to re-fetch flake inputs before evaluating.

`--profile` is rejected for every system command; it only means something for
`sync`/`update`/`list`/`status`.

## Whole config

| Command | Does | Runs |
| --- | --- | --- |
| `ds upgrade` | Update the system lock, build, update the profile, switch | see order below |
| `ds status` | Current system generation and profile counts | `nixos-version`, `nixos-rebuild list-generations`, `ds_profile.py status` |

### `ds upgrade` order

1. `nix flake update` in `~/donnix` (system lock), with `--refresh` when
   requested.
2. `nixos-rebuild build --flake ~/donnix#<host>` — **before** touching the
   profile or activating.
3. `ds update` — upgrade every managed profile element.
4. `nixos-rebuild switch --flake ~/donnix#<host>`.

Because the system is built before anything is activated, a failed build leaves
the running system untouched. The switch only happens after the profile update,
so a failed update aborts before activation. The profile stays at its previous
generation and `ds rollback profile` (or `nix profile rollback`) restores it.

## Rollback

| Command | Does | Runs |
| --- | --- | --- |
| `ds rollback system` | Roll back the system generation | `nixos-rebuild switch --rollback` |
| `ds rollback profile` | Roll back the entire user profile | `nix profile rollback` |

Both prompt for confirmation; `--yes`/`-y` skips it, and non-interactive runs
without `--yes` refuse rather than assume an answer.

> [!WARNING]
> **System rollback** only affects the system generation — it does not touch
> the profile.
>
> **Profile rollback is whole-profile.** It reverts every profile element,
> including ad-hoc additions and removals made after that generation. Nothing
> is deleted from the store, so you can roll forward again by re-running the
> command that changed things.

Both rollback commands are local-only; use `--force` to run them for another
host deliberately.

## Notes and warnings

### nixpkgs is pinned for the system only

Both hosts share `~/donnix/flake.lock`, which pins nixpkgs to a commit. `ds
upgrade` updates it; `ds update` does not. Profile packages are independent:
bare names use the rolling `nixpkgs/nixpkgs-unstable` prefix, and every
unpinned declaration follows its source on `ds sync` (and `ds update`). Only an
explicit pin (`?rev=`, a 40-hex commit, `?narHash=`, or a pinned `nixpkgs =`
prefix) freezes a profile element.

### Refreshing does not move a pinned input

`--refresh` re-fetches flake inputs but leaves a `?rev=` pin in `flake.nix`
where it is; the lock follows the pin, so bumping such an input means editing
the pin (then re-locking), not just refreshing.

### Untracked files are invisible to the system flake

The system flake is a path flake: Nix only sees files tracked by git. A new
module that was never `git add`ed silently does not exist, so a rebuild looks
successful but changes nothing. `ds build`, `ds dry`, `ds test`, `ds switch`,
`ds boot`, and `ds upgrade` warn when `~/donnix` has untracked files:

```bash
git -C ~/donnix add -A
```

Profile manifests are read directly with `nix eval --file`, so this does not
apply to `ds sync`/`update`/`list`.

### Ad-hoc elements

`nix profile add` elements outside the declared set are reported by `ds list`
and are never removed or upgraded. To promote one, add its exact ref to the
manifest and run `ds sync`: the element has a declared name, so sync replaces it
from the declared source in place and reports `replacing '<name>' (installed
from X) with Y`. Pruning only looks at names `ds` manages, so nothing ad-hoc is
ever removed.

## Legacy aliases

The old flag-only interface still works:

| Alias | Equivalent |
| --- | --- |
| `ds --update [TARGET...]` | `ds update [TARGET...]` |
| `ds --dry-run` | `ds sync --dry-run` |
| `ds --list` | `ds list` |
| `ds --profile PATH` | as an option on `sync`/`update`/`list`/`status` only |

See also: [PROFILE.md](PROFILE.md) for the manifest and state workflow, and
[MIGRATION.md](MIGRATION.md) for the raw `nixos-rebuild` reference.
