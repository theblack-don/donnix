# User profile: declared packages with `ds`

`~/donnix/hosts/<host>/profile.nix` is a plain Nix file that declares the
packages you want in your user profile. Each declared installable is installed
as its **own normal `nix profile` element** (dcli-style), not packed into one
`buildEnv`. `ds` ("don sync") keeps that set in sync for the current host, and
`ds update` upgrades it.

- One manifest per host: `hosts/nixnixlinux/profile.nix`,
  `hosts/nixnix/profile.nix`.
- One declared installable = one profile element, named the way Nix names it.
- Ad-hoc `nix profile add` elements are separate and are never touched.
- There is **no profile flake and no profile lock file**. `ds` keeps a
  fingerprint of each source's own lock in its state instead. Adding a flake
  does not move anything for the other host.

## Files

```text
hosts/nixnixlinux/profile.nix  declared installables for nixnixlinux
hosts/nixnix/profile.nix  declared installables for nixnix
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

A `nixpkgs =` prefix pinned to a commit or `?rev=` makes every bare name pinned
too, since the prefix is pasted verbatim into each installable.

## Element names and adoption

Nix derives an element name from the flake ref. `ds` ports that rule
(`getNameFromURL`):

1. a `?dir=` query value wins;
2. otherwise the last attribute of the fragment, unless it is `default` or a
   `defaultPackage.*` path;
3. otherwise the repository name for `github`/`gitlab`/`sourcehut`, or the
   directory name for `git`/`path` refs.

`ds` matches a declaration to an element by **name only**:

| Situation | Action |
| --- | --- |
| element missing | resolve, then add |
| mapped, but the mapping disagrees with the profile (source, installable, or store paths changed) | resolve, then remove + re-add (repair) |
| unmapped element whose source matches the declaration | adopt it when its store paths already cover the resolution, else remove + re-add |
| unmapped element from a different source | replace it from the declared source, with a `replacing '<name>' (installed from X) with Y` notice |
| mapped and healthy | left alone, unless its source moved (see below) |

Nothing aborts on a mismatch and no silent `foo-1` is ever created: the declared
name is always the element that ends up installed. The old
`element 'foo' already exists with different store paths` abort is gone — that
situation is now a repair. Elements no declaration claims are ad-hoc and are
never touched.

Adoption is by name only; `ds` no longer searches the profile for an unrelated
element with matching store paths. Elements inherited from dcli keep their name,
so `ds` adopts or replaces them in place.

## Latest resolution and pins

Every `ds sync` brings each **unpinned** declaration to the latest resolution of
that declaration. `ds` compares a fingerprint of the source's own lock (its
revision plus every input's revision and `narHash`) with the one stored in
state; it only re-resolves and re-adds an element when that fingerprint moved.
There is one `nix flake metadata --no-write-lock-file` call per distinct source
per run, and zero calls while editing a local project.

A declaration is pinned when it names an immutable source:

1. a `rev` query key: `github:owner/repo?rev=<sha>`;
2. a 40-hex commit in the flake path: `github:owner/repo/<sha>#pkg`, or the last
   segment of a `git+…` ref;
3. a `?narHash=` query key or a `tarball:` ref with one;
4. a globally pinned `nixpkgs =` prefix in the manifest (bare names inherit it).

Branch prefixes are **not** pins: `nixpkgs/nixpkgs-unstable`,
`nixpkgs/nixos-26.05`, `github:owner/repo/stable` all move with their branch.
Pinned declarations install exactly the pin and are never reported as a latest
refresh; a damaged pinned element is reinstalled at the same pin.

Local sources (`path:` and `git+file:`) are not latest-checked on `sync`: they
are rebuilt by `ds update`, and by `sync` when they are missing or their declared
`ref` changed. That avoids a profile generation per run while editing a local
project.

`ds sync --frozen` skips the latest check entirely: it repairs missing or broken
elements and does nothing else.

## State

`ds` records what it manages in
`${XDG_STATE_HOME:-~/.local/state}/donnix/profiles/`:

- `<host>.json` for the default profile;
- `<host>-<sha256(profile path)[:12]>.json` for a `--profile` path.

```json
{
  "version": 2,
  "host": "nixnixlinux",
  "profilePath": "/home/don/.local/state/nix/profiles/profile",
  "profileGeneration": 94,
  "manifestPath": "/home/don/donnix/hosts/nixnixlinux/profile.nix",
  "updatedAt": "2026-12-13T22:00:00+00:00",
  "managed": {
    "helix": {
      "installable": "nixpkgs/nixpkgs-unstable#helix",
      "originalUrl": "flake:nixpkgs/nixpkgs-unstable",
      "attrPath": "legacyPackages.x86_64-linux.helix",
      "priority": 5,
      "storePaths": ["/nix/store/...-helix-25.05"],
      "locked": "9f2c…"
    }
  }
}
```

- `managed` is keyed by **element name**; `installable` is what the declaration
  last resolved to, and `locked` is the source-lock fingerprint recorded when
  the element was installed. `locked` is `null` for pinned and local sources.
- Writes are atomic (tempfile in the same directory, `fsync`, `os.replace`),
  file mode `0600`, directory `0700`.
- A whole run holds an `fcntl.flock` on `<state>.lock`.
- Missing or corrupt state is backed up and rebuilt from the installed profile
  without pruning by `sync`/`update`; `list`/`status` rebuild it in memory
  only.
- Host or profile mismatch is treated as stale: back up and rebuild.
- A newer `version` is refused.
- On load, a managed element that vanished is dropped; an element whose
  `originalUrl`/`attrPath` changed is **kept** and repaired by the next sync.
- `version: 1` state (keyed by installable, with an `element` field) is migrated
  automatically: the entry is re-keyed by element name, the recorded installable
  is preserved, `locked` becomes `null`, the file is backed up and rewritten as
  v2. Nothing is dropped and `--rebuild-state` is never implied; the first sync
  after the migration repairs the drift it finds.

`ds list` and `ds status` read the state but do not rewrite it, migrate, or
build anything.

## Commands

```bash
ds                       # install missing declared packages; refresh moved sources
ds sync --dry-run        # resolve and report; no profile write
ds sync --frozen         # repair only: skip the latest check
ds sync --prune          # force pruning of managed packages no longer declared
ds sync --no-prune       # keep those installed as ad-hoc instead
ds sync --rebuild-state  # discard state and rebuild it from the profile
ds update                # upgrade every managed element
ds update helix gh       # upgrade selected elements (installable, element, or raw entry)
ds list                  # declared vs installed elements, plus ad-hoc elements
ds status                # system generation + profile counts
```

`ds sync --dry-run` **resolves** (builds) the declarations it would add, adopt,
or refresh, because that is how it learns the target store paths; it never
writes the profile. `--frozen --dry-run` adds
`note: skipped latest-check for N unpinned element(s) (--frozen)`.

## Prune

Pruning is decided per host by the manifest and can be overridden per run. It
works by **element name**: a managed name that no longer appears in the manifest
is an extra.

- `prune = true` (nixnix): managed elements no longer declared are removed, but
  only while their `originalUrl`/`attrPath` still match the state; otherwise
  they are unmanaged and left installed.
- `prune = false` (nixnixlinux): the mapping is dropped and the element is left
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
- Pinned refs (`?rev=`, a 40-hex commit in the path, `?narHash=`/`tarball:`) are
  skipped with a warning; `nix profile upgrade` would not move them anyway.
- Local `path:` and `git+file:` sources are re-resolved here: `ds update` is
  what moves them, `sync` leaves them alone.
- `path:` refs copy the working tree on each update, including uncommitted
  edits. `git+file://` refs use the committed tree at the ref, so uncommitted
  edits are ignored; a ref pinned with `?rev=` does not move.
- After upgrading, `ds` refreshes the state's store paths and lock fingerprint.

## Automatic migration

The old single `<host>-env` element (`nixtop-env`, `nixnix-env`, and the
compatibility alias `don-env`) is migrated automatically on `ds sync` and
`ds update`:

1. `ds` resolves every declared installable first (preflight); a build failure
   changes nothing.
2. A non-legacy element that already has a declared name is kept when it already
   matches the declaration, and replaced (`replacing '<name>' (installed from X)
   with Y`) when it does not.
3. `--dry-run` prints `would migrate <legacy> -> N elements` and the list, then
   returns.
4. Otherwise `ds` removes the legacy element(s) and the replaced elements, adds
   the declarations that are missing, maps the new elements by name, and writes
   v2 state. `ghc` and any other ad-hoc element are left alone.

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

- **Always latest.** Each `ds sync` brings every unpinned, non-local
  declaration to the latest resolution of that declaration: one lock-metadata
  call per distinct source, plus a rebuild only when the source's lock moved.
  To freeze an element, pin it (`?rev=<sha>`, a 40-hex commit in the flake path,
  `?narHash=`/`tarball:`, or a pinned `nixpkgs =` prefix). Branch names such as
  `nixpkgs-unstable` and `nixos-26.05` are not pins; release branches move.
- **Local sources move on `ds update` only.** While you edit a `path:` project,
  `ds sync` does not re-resolve it, so it costs no profile generation per run.
- **Offline is safe.** If `nix flake metadata` fails, `ds` warns once per source
  and leaves those elements alone instead of failing the run.
- **Collisions.** If two packages provide the same file, `nix profile add`
  fails with Nix's "existing package already provides" error. The state is
  written only after the profile is re-listed, so the next `ds sync` recovers.
- **No profile flake, no `result`.** Nothing builds one, so there is no
  `result` symlink to leak into a `path:` input.
- **Test safely.** `ds --profile /tmp/test-profile ...` uses that path and a
  hashed state file. Combined with `--host`, the local-host guard is skipped
  for profile commands.
- **nixnix is live.** `hosts/nixnix/hardware-configuration.nix` is the real
  file copied from `/etc/nixos`, and `hosts/nixnix/profile.nix` declares 46
  packages with `prune = true`. See
  [../hosts/nixnix/README.md](../hosts/nixnix/README.md).
