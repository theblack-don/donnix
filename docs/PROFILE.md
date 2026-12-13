# User profile: declared packages with `ds`

`~/donnix/profile/hosts/<host>.nix` is a plain Nix file that declares the
packages you want in your user profile. Each declared installable is installed
as its **own normal `nix profile` element** (dcli-style), not packed into one
`buildEnv`. `ds` ("don sync") keeps that set in sync for the current host, and
`ds update` upgrades it.

- One manifest per host: `profile/hosts/nixtop.nix`,
  `profile/hosts/nixnix.nix`.
- One declared installable = one profile element, named the way Nix names it.
- Ad-hoc `nix profile add` elements are separate and are never touched.
- There is **no profile flake and no profile lock**. Adding a flake does not
  move anything for the other host.

## Files

```text
profile/hosts/nixtop.nix  declared installables for nixtop
profile/hosts/nixnix.nix  declared installables for nixnix
scripts/ds                dispatcher: profile and system commands
scripts/ds_profile.py     profile logic (manifest, state, resolve, add/prune)
```

The manifests are read with `nix eval --json --file`, so they are data, not a
flake: no `flake.nix`, no lock, no `git add` requirement.

## Manifest schema

```nix
{
  nixpkgs = "nixpkgs/nixpkgs-unstable";  # prefix for bare names
  allowUnfree = true;                    # sets NIXPKGS_ALLOW_UNFREE=1
  prune = false;                         # remove managed packages no longer declared

  packages = [
    "helix"                       # bare -> <nixpkgs>#helix
    "nixpkgs#jq"                  # literal: global registry (check nix registry list)
    "github:amaanq/helium-flake#default"
    "path:/home/don/Projects/gyro4u#gyro4u"
    "git+file:///home/don/Projects/kineticwe?ref=kineticwe-2.0&shallow=1#xdg-desktop-portal-kwe"
  ];
}
```

A manifest may also be a bare list; then the defaults apply
(`nixpkgs = "nixpkgs/nixpkgs-unstable"`, `allowUnfree = false`,
`prune = false`).

### Expansion rules

- A string without `#`, `:` or `/` is a bare name and becomes
  `<nixpkgs>#<name>`.
- A leading `~/` or `path:~/` expands to `$HOME`.
- Everything else passes through unchanged.
- Non-strings, empty or whitespace-only entries, and duplicates **after**
  expansion are rejected before anything runs.

### Registry caveat

Bare names deliberately use the explicit prefix
`nixpkgs/nixpkgs-unstable#<name>` and bypass the registry. A literal
`nixpkgs#<name>` is left alone and follows the registry. A flake-based system
pins `flake:nixpkgs` in the system registry to its own 26.05 source, and that
pin wins over the global unstable alias. Elements with bare `flake:nixpkgs`
refs can therefore fail or follow 26.05; explicit
`nixpkgs/nixpkgs-unstable#<name>` refs avoid this. Use an explicit ref such as
`nixpkgs/nixos-26.05#<name>` when you mean a system-release package.

## Element names and adoption

Nix derives an element name from the flake ref. `ds` ports that rule
(`getNameFromURL`):

1. a `?dir=` query value wins;
2. otherwise the last attribute of the fragment, unless it is `default` or a
   `defaultPackage.*` path;
3. otherwise the repository name for `github`/`gitlab`/`sourcehut`, or the
   directory name for `git`/`path` refs.

`ds` matches a declaration to an existing element in this order:

1. its **state mapping** (what it installed last time);
2. an **unmanaged element whose store paths cover the resolved paths** — a
   subset match, so multi-output packages such as `eza` (which also carries a
   `man` output) still adopt correctly;
3. the **expected element name**, if the store paths overlap.

If the expected name already exists with different store paths, sync aborts:

```text
element 'foo' already exists with different store paths; remove it or declare that exact ref
```

`ds` never creates a silent `foo-1`. Remove the conflicting element with
`nix profile remove <element>` or declare the exact ref that is installed.

Elements adopted from dcli may have `originalUrl = flake:nixpkgs` (dcli used
bare `nixpkgs#` refs). Adoption matches resolved store paths, but `ds sync`
then refreshes a stale ref by removing the element and re-adding the manifest
installable; `ds update` does the same for selected stale elements. The store
paths are unchanged when the source snapshot already matches.

## State

`ds` records what it manages in
`${XDG_STATE_HOME:-~/.local/state}/donnix/profiles/`:

- `<host>.json` for the default profile;
- `<host>-<sha256(profile path)[:12]>.json` for a `--profile` path.

```json
{
  "version": 1,
  "host": "nixtop",
  "profilePath": "/home/don/.local/state/nix/profiles/profile",
  "profileGeneration": 94,
  "manifestPath": "/home/don/donnix/profile/hosts/nixtop.nix",
  "updatedAt": "2026-12-12T22:00:00+00:00",
  "managed": {
    "nixpkgs/nixpkgs-unstable#helix": {
      "element": "helix",
      "originalUrl": "flake:nixpkgs/nixpkgs-unstable",
      "attrPath": "legacyPackages.x86_64-linux.helix",
      "priority": 5,
      "storePaths": ["/nix/store/...-helix-25.05"]
    }
  }
}
```

- Writes are atomic (tempfile in the same directory, `fsync`, `os.replace`),
  file mode `0600`, directory `0700`.
- A whole run holds an `fcntl.flock` on `<state>.lock`.
- Missing or corrupt state is backed up and rebuilt from the installed profile
  without pruning by `sync`/`update`; `list`/`status` rebuild it in memory
  only.
- Host or profile mismatch is treated as stale: back up and rebuild.
- A newer `version` is refused.
- On load, a managed element that vanished is dropped; an element whose
  `originalUrl`/`attrPath` changed is unmanaged (left installed) with a warning
  and is never pruned automatically.

`ds list` and `ds status` read the state but do not rewrite it, migrate, or
build anything.

## Commands

```bash
ds                       # install missing declared packages; prune per manifest
ds sync --dry-run        # resolve and report; no profile write
ds sync --prune          # force pruning of managed packages no longer declared
ds sync --no-prune       # keep those installed as ad-hoc instead
ds sync --rebuild-state  # discard state and rebuild it from the profile
ds update                # upgrade every managed element
ds update helix gh       # upgrade selected elements (installable, element, or raw entry)
ds list                  # declared vs installed elements, plus ad-hoc elements
ds status                # system generation + profile counts
```

`ds sync --dry-run` **resolves** (builds) the declarations it would add or
migrate, because that is how it learns the target store paths; it never writes
the profile.

## Prune

Pruning is decided per host by the manifest and can be overridden per run.

- `prune = true` (nixnix): managed elements no longer declared are removed, but
  only while their `originalUrl`/`attrPath` still match the state; otherwise
  they are unmanaged and left installed.
- `prune = false` (nixtop): the mapping is dropped and the element is left
  installed, reported as `left installed as ad-hoc: <element>`.
- `--prune` / `--no-prune` override the manifest for one run.
- If `prune` is on and the manifest declares nothing while managed elements
  exist, sync refuses unless `--yes` is passed.

Only **managed** elements are ever pruned. Ad-hoc elements are never removed or
upgraded.

## Update

`ds update` upgrades managed elements with `nix profile upgrade`, never
`--all`.

- With no targets it updates every managed declaration; declarations that are
  not installed are reported and skipped (run `ds sync` first).
- A target may be the expanded installable, the element name, or the raw
  manifest entry. Unknown, ad-hoc, ambiguous, or not-installed targets are
  rejected.
- `--dry-run` resolves each target and reports the store-path change without
  touching the profile.
- Refs pinned with `?rev=` are skipped by Nix; `ds` warns instead of pretending
  they moved.
- Local `path:` projects are re-resolved, so `ds update` picks up their
  working-tree edits.
- `path:` refs copy the working tree on each update, including uncommitted
  edits. `git+file://` refs use the committed tree at the ref, so uncommitted
  edits are ignored; a ref pinned with `?rev=` does not move.
- After upgrading, `ds` refreshes the state's store paths.

## Automatic migration

The old single `<host>-env` element (`nixtop-env`, `nixnix-env`, and the
compatibility alias `don-env`) is migrated automatically on `ds sync` and
`ds update`:

1. `ds` resolves every declared installable first (preflight); a build failure
   changes nothing.
2. Expected element names are checked against non-legacy elements.
3. `--dry-run` prints `would migrate <legacy> -> N elements` and the list, then
   returns.
4. Otherwise `ds` removes the legacy element(s), adds all declarations in one
   `nix profile add`, maps the new elements by store path/name, and writes
   fresh state. `ghc` and any other ad-hoc element are left alone.

If the add fails after the legacy removal, `ds` prints the rollback command:

```bash
nix profile rollback --profile ~/.local/state/nix/profiles/profile
```

Migration runs once; afterwards sync is incremental.

## Normal profile commands

The profile is a normal `nix profile`; `ds` does not hide it.

```bash
nix profile list                       # every element with store paths
nix profile diff-closures              # what changed between generations
nix profile rollback                   # whole-profile rollback
nix profile remove <element>           # remove one element by name
nix profile add nixpkgs#somepkg        # ad-hoc; ds leaves it alone
```

## Caveats

- **No lock.** Each `ds sync` only resolves declarations that are missing or
  unmapped; it does not move packages that are already managed. Use
  `ds update` to move flake refs and collect local `path:` edits.
- **Collisions abort.** If two packages provide the same file, `nix profile
  add` fails with Nix's "existing package already provides" error. The state is
  written only after the profile is re-listed, so the next `ds sync` recovers.
- **No `profile/result`.** Nothing builds a profile flake, so there is no
  `result` symlink to leak into a `path:` input.
- **Test safely.** `ds --profile /tmp/test-profile ...` uses that path and a
  hashed state file. Combined with `--host`, the local-host guard is skipped
  for profile commands.
- **nixnix is live.** `hosts/nixnix/hardware-configuration.nix` is the real
  file copied from `/etc/nixos`, and `profile/hosts/nixnix.nix` declares 46
  packages with `prune = true`. See
  [../hosts/nixnix/README.md](../hosts/nixnix/README.md).
