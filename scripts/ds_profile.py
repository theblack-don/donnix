#!/usr/bin/env python3
"""Sync declared user-profile packages as one normal `nix profile` element each.

Invoked by scripts/ds; see docs/PROFILE.md. Standard library only.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlsplit

STATE_VERSION = 2
DEFAULT_NIXPKGS = "nixpkgs/nixpkgs-unstable"
DEFAULT_PROFILE = "~/.local/state/nix/profiles/profile"

MANIFEST_APPLY = """v:
let m = if builtins.isList v then { packages = v; } else v;
in {
  packages = m.packages;
  nixpkgs = m.nixpkgs or "nixpkgs/nixpkgs-unstable";
  allowUnfree = m.allowUnfree or false;
  prune = m.prune or false;
}"""

ATTR_RE = re.compile(r"^((?:[a-zA-Z0-9_-]+\.)*)([a-zA-Z0-9_-]+)(\^.*)?$")
PATH_SEGMENT_RE = re.compile(r".*/([a-zA-Z0-9_-]+)")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")
GIT_PROVIDERS = {"github", "gitlab", "sourcehut"}
DROPPED_QUERY_KEYS = {"shallow", "lastModified"}


class DsError(Exception):
    pass


def say(message: str) -> None:
    print(f"ds_profile: {message}", file=sys.stderr)


def die(message: str) -> None:
    raise DsError(message)


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def run_quiet(cmd: list[str], env_extra: dict[str, str] | None = None):
    env = os.environ.copy()
    if env_extra:
        env.update(env_extra)
    try:
        return subprocess.run(cmd, capture_output=True, text=True, env=env)
    except FileNotFoundError:
        die(f"command not found: {cmd[0]}")


def run_stdout(cmd: list[str], env_extra: dict[str, str] | None = None):
    """Capture stdout, leave stderr attached so build progress is visible."""
    env = os.environ.copy()
    if env_extra:
        env.update(env_extra)
    try:
        return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=None, text=True, env=env)
    except FileNotFoundError:
        die(f"command not found: {cmd[0]}")


def run_live(cmd: list[str], env_extra: dict[str, str] | None = None):
    env = os.environ.copy()
    if env_extra:
        env.update(env_extra)
    try:
        return subprocess.run(cmd, text=True, env=env)
    except FileNotFoundError:
        die(f"command not found: {cmd[0]}")


# --------------------------------------------------------------------------
# Manifest


def evaluate_manifest(path: str) -> dict:
    if not os.path.isfile(path):
        die(f"manifest not found: {path}")
    cp = run_quiet(["nix", "eval", "--json", "--file", path, "--apply", MANIFEST_APPLY])
    if cp.returncode != 0:
        die(f"failed to evaluate manifest {path}:\n{cp.stderr.strip()}")
    try:
        data = json.loads(cp.stdout)
    except json.JSONDecodeError as exc:
        die(f"manifest {path} did not produce JSON: {exc}")
    if not isinstance(data, dict):
        die(f"manifest {path} must evaluate to an attribute set")
    return data


def expand_entry(entry: str, nixpkgs: str) -> str:
    if entry.startswith("~/"):
        entry = os.path.expanduser(entry)
    elif entry.startswith("path:~"):
        entry = "path:" + os.path.expanduser(entry[len("path:"):])
    if "#" not in entry and ":" not in entry and "/" not in entry:
        entry = f"{nixpkgs}#{entry}"
    return entry


class Manifest:
    def __init__(self, path: str):
        self.path = os.path.abspath(os.path.expanduser(path))
        data = evaluate_manifest(self.path)

        packages = data.get("packages")
        if not isinstance(packages, list):
            die(f"{self.path}: 'packages' must be a list")

        nixpkgs = data.get("nixpkgs", DEFAULT_NIXPKGS)
        if not isinstance(nixpkgs, str) or not nixpkgs.strip():
            die(f"{self.path}: 'nixpkgs' must be a non-empty string")
        allow_unfree = data.get("allowUnfree", False)
        if not isinstance(allow_unfree, bool):
            die(f"{self.path}: 'allowUnfree' must be true or false")
        prune = data.get("prune", False)
        if not isinstance(prune, bool):
            die(f"{self.path}: 'prune' must be true or false")

        self.nixpkgs = nixpkgs.strip()
        self.allow_unfree = allow_unfree
        self.prune = prune
        self.raw: list[str] = []
        self.expanded: list[str] = []
        seen: dict[str, str] = {}

        for item in packages:
            if not isinstance(item, str):
                die(f"{self.path}: every package entry must be a string")
            entry = item.strip()
            if not entry:
                die(f"{self.path}: empty package entry")
            installable = expand_entry(entry, self.nixpkgs)
            if installable in seen:
                die(
                    f"{self.path}: duplicate package entry '{installable}'"
                    f" (from '{seen[installable]}' and '{entry}')"
                )
            seen[installable] = entry
            self.raw.append(entry)
            self.expanded.append(installable)


# --------------------------------------------------------------------------
# Profile


def profile_abspath(path: str) -> str:
    return os.path.abspath(os.path.expanduser(path))


def profile_list(profile: str) -> dict:
    cp = run_quiet(["nix", "profile", "list", "--json", "--profile", profile])
    if cp.returncode != 0:
        die(f"nix profile list failed for {profile}:\n{cp.stderr.strip()}")
    try:
        data = json.loads(cp.stdout)
    except json.JSONDecodeError as exc:
        die(f"nix profile list returned invalid JSON for {profile}: {exc}")
    elements = data.get("elements")
    if not isinstance(elements, dict):
        die(f"nix profile list returned no element map for {profile}")
    return elements


def generation(profile: str) -> int | None:
    try:
        target = os.readlink(profile)
    except OSError:
        return None
    match = re.search(r"-(\d+)-link$", target)
    return int(match.group(1)) if match else None


def store_label(path: str) -> str:
    base = os.path.basename(path)
    if "-" in base:
        return base.split("-", 1)[1]
    return base


def describe_store_paths(paths: list[str]) -> str:
    if not paths:
        return "-"
    label = store_label(paths[0])
    if len(paths) > 1:
        label += f" (+{len(paths) - 1})"
    return label


def covers(element: dict, paths: list[str]) -> bool:
    stored = element.get("storePaths") or []
    return bool(paths) and set(paths) <= set(stored)


# --------------------------------------------------------------------------
# Names (port of Nix's getNameFromURL)


def expected_name(installable: str) -> str:
    parts = urlsplit(installable)
    query = parse_qs(parts.query, keep_blank_values=True)
    if "dir" in query and query["dir"]:
        directory = query["dir"][0].rstrip("/")
        if directory:
            return directory
    match = ATTR_RE.match(parts.fragment)
    if match and match.group(1) != "defaultPackage." and match.group(2) != "default":
        return match.group(2)
    path = parts.path.rstrip("/")
    if parts.scheme in GIT_PROVIDERS:
        segments = [segment for segment in path.split("/") if segment]
        if len(segments) >= 2:
            return segments[1]
    if parts.scheme.startswith("git"):
        match = PATH_SEGMENT_RE.match(path)
        if match:
            return match.group(1)
    match = PATH_SEGMENT_RE.match(path)
    if match:
        return match.group(1)
    return "undefined"


def expected_original_url(installable: str) -> str:
    base = installable.split("#", 1)[0]
    if urlsplit(base).scheme:
        return base
    return "flake:" + base


def norm_url(url: str | None) -> str:
    if not url:
        return ""
    return url.split("#", 1)[0].split("?", 1)[0].rstrip("/")


def source_identity(url: str | None) -> str:
    """Flake ref without its fragment or per-evaluation query keys."""
    if not url:
        return ""
    base = url.split("#", 1)[0]
    if base.startswith("flake:"):
        base = base[len("flake:"):]
    base, _, query = base.partition("?")
    base = base.rstrip("/")
    if not query:
        return base
    params = parse_qs(query, keep_blank_values=True)
    kept = [
        (key, value)
        for key in sorted(params)
        if key not in DROPPED_QUERY_KEYS
        for value in params[key]
    ]
    if not kept:
        return base
    return f"{base}?{urlencode(kept)}"


def source_matches(element: dict, mapping: dict) -> bool:
    return (
        element.get("originalUrl") == mapping.get("originalUrl")
        and element.get("attrPath") == mapping.get("attrPath")
    )


def ref_drift(element: dict, installable: str) -> bool:
    return source_identity(element.get("originalUrl")) != source_identity(
        expected_original_url(installable)
    )


def is_local_source(installable: str) -> bool:
    return urlsplit(installable).scheme in ("path", "git+file")


def pin_of(installable: str) -> str | None:
    """Pin tag when the declaration names an immutable source, else None."""
    parts = urlsplit(installable)
    query = parse_qs(parts.query, keep_blank_values=True)
    rev = (query.get("rev") or [""])[0]
    if rev:
        return f"rev:{rev}"
    commit = ref_commit(parts)
    if commit:
        return f"commit:{commit}"
    nar_hash = (query.get("narHash") or [""])[0]
    if nar_hash:
        return f"narHash:{nar_hash}"
    return None


def ref_commit(parts) -> str | None:
    segments = [segment for segment in parts.path.rstrip("/").split("/") if segment]
    if parts.scheme in GIT_PROVIDERS:
        if len(segments) >= 3 and COMMIT_RE.match(segments[2]):
            return segments[2]
    elif parts.scheme.startswith("git") and segments and COMMIT_RE.match(segments[-1]):
        return segments[-1]
    return None


_LOCKED_CACHE: dict[str, str | None] = {}
_LOCKED_WARNED: set[str] = set()


def locked_fingerprint(base: str) -> str | None:
    """Digest of a flake's current lock; one metadata call per base per run."""
    if base in _LOCKED_CACHE:
        return _LOCKED_CACHE[base]
    digest = None
    cp = run_quiet(["nix", "flake", "metadata", "--json", "--no-write-lock-file", base])
    if cp.returncode == 0:
        try:
            digest = lock_digest(json.loads(cp.stdout))
        except json.JSONDecodeError:
            digest = None
    if digest is None:
        if base not in _LOCKED_WARNED:
            _LOCKED_WARNED.add(base)
            say(f"warning: cannot read flake metadata for {base}; skipping the latest check")
    _LOCKED_CACHE[base] = digest
    return digest


def lock_digest(metadata) -> str | None:
    if not isinstance(metadata, dict):
        return None
    locked = metadata.get("locked")
    if not isinstance(locked, dict) or not (locked.get("rev") or locked.get("narHash")):
        return None
    lines = [f"root\t{locked.get('rev') or ''}\t{locked.get('narHash') or ''}"]
    locks = metadata.get("locks")
    nodes = locks.get("nodes") if isinstance(locks, dict) else None
    if isinstance(nodes, dict):
        for name in sorted(nodes):
            node = nodes[name]
            entry = node.get("locked") if isinstance(node, dict) else None
            if isinstance(entry, dict) and (entry.get("rev") or entry.get("narHash")):
                lines.append(f"{name}\t{entry.get('rev') or ''}\t{entry.get('narHash') or ''}")
    return hashlib.sha256("\n".join(lines).encode()).hexdigest()


def current_locked(
    installable: str, previous: str | None = None, *, probe: bool = True
) -> str | None:
    """Fingerprint to record for an element that is healthy or just installed."""
    if pin_of(installable) or is_local_source(installable):
        return None
    if not probe:
        return previous
    return locked_fingerprint(expected_original_url(installable)) or previous


# --------------------------------------------------------------------------
# State


def state_dir() -> Path:
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return Path(base) / "donnix" / "profiles"


def state_path(host: str, profile: str) -> Path:
    default = profile_abspath(DEFAULT_PROFILE)
    if profile == default:
        return state_dir() / f"{host}.json"
    digest = hashlib.sha256(profile.encode()).hexdigest()[:12]
    return state_dir() / f"{host}-{digest}.json"


class FileLock:
    def __init__(self, path: Path):
        self.path = path
        self.handle = None

    def __enter__(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        os.chmod(self.path.parent, 0o700)
        self.handle = open(self.path, "a+")
        os.chmod(self.path, 0o600)
        fcntl.flock(self.handle, fcntl.LOCK_EX)
        return self

    def __exit__(self, exc_type, exc, tb):
        fcntl.flock(self.handle, fcntl.LOCK_UN)
        self.handle.close()
        return False


def read_state_file(path: Path):
    if not path.exists():
        return None, "missing"
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, json.JSONDecodeError) as exc:
        return None, f"corrupt ({exc})"
    if not isinstance(data, dict):
        return None, "corrupt (not a JSON object)"
    return data, "ok"


def backup_state(path: Path, reason: str) -> None:
    if not path.exists():
        return
    stamp = datetime.now().strftime("%Y%m%dT%H%M%S")
    destination = path.with_name(path.name + f".bak-{stamp}")
    shutil.copy2(path, destination)
    os.chmod(destination, 0o600)
    say(f"state: backed up {path} -> {destination} ({reason})")


def write_state(path: Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    state["updatedAt"] = now_iso()
    fd, temporary = tempfile.mkstemp(dir=str(path.parent), prefix=path.name + ".", suffix=".tmp")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(state, handle, indent=2)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temporary, path)
        try:
            dir_fd = os.open(str(path.parent), os.O_DIRECTORY)
        except OSError:
            return
        try:
            os.fsync(dir_fd)
        finally:
            os.close(dir_fd)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def element_mapping(installable: str, element: dict, locked: str | None) -> dict:
    return {
        "installable": installable,
        "originalUrl": element.get("originalUrl"),
        "attrPath": element.get("attrPath"),
        "priority": element.get("priority"),
        "storePaths": list(element.get("storePaths") or []),
        "locked": locked,
    }


def new_state(host: str, manifest: Manifest, profile: str, managed: dict) -> dict:
    return {
        "version": STATE_VERSION,
        "host": host,
        "profilePath": profile,
        "profileGeneration": generation(profile),
        "manifestPath": manifest.path,
        "updatedAt": now_iso(),
        "managed": managed,
    }


def reconcile_state(state: dict, elements: dict) -> None:
    managed = state.setdefault("managed", {})
    for name in list(managed):
        mapping = managed[name]
        if not isinstance(mapping, dict):
            say(f"state: dropping '{name}' (not an object)")
            del managed[name]
        elif elements.get(name) is None:
            say(f"state: dropping '{name}'; element is no longer installed")
            del managed[name]
        elif not source_matches(elements[name], mapping):
            say(f"state: keeping '{name}' for repair (source changed)")


def rebuild_state(
    host: str, manifest: Manifest, profile: str, elements: dict, reason: str, *, announce: bool = True
) -> dict:
    if announce:
        say(f"state: rebuilding from the profile ({reason})")
    managed = {}
    for installable in manifest.expanded:
        name = expected_name(installable)
        element = elements.get(name)
        if element is None or name in managed:
            continue
        if source_identity(element.get("originalUrl")) != source_identity(
            expected_original_url(installable)
        ):
            continue
        managed[name] = element_mapping(installable, element, None)
    return new_state(host, manifest, profile, managed)


def migrate_v1_state(data: dict) -> dict:
    managed = {}
    for installable, mapping in (data.get("managed") or {}).items():
        if not isinstance(mapping, dict):
            continue
        name = mapping.get("element")
        if not isinstance(name, str) or not name:
            name = expected_name(installable)
        managed[name] = {
            "installable": installable,
            "originalUrl": mapping.get("originalUrl"),
            "attrPath": mapping.get("attrPath"),
            "priority": mapping.get("priority"),
            "storePaths": list(mapping.get("storePaths") or []),
            "locked": None,
        }
    data["version"] = STATE_VERSION
    data["managed"] = managed
    return data


def load_state(
    args,
    manifest: Manifest,
    profile: str,
    elements: dict,
    path: Path,
    *,
    write: bool,
    backup: bool,
):
    if getattr(args, "rebuild_state", False):
        reason = "--rebuild-state"
        if backup:
            backup_state(path, reason)
        state = rebuild_state(
            args.host, manifest, profile, elements, reason, announce=write
        )
        if write:
            write_state(path, state)
        return state, "rebuilt"

    data, health = read_state_file(path)
    if data is None:
        if backup and health != "missing":
            backup_state(path, health)
        state = rebuild_state(args.host, manifest, profile, elements, health, announce=write)
        if write:
            write_state(path, state)
        return state, health

    version = data.get("version")
    if isinstance(version, int) and version > STATE_VERSION:
        die(f"state {path} was written by a newer ds (version {version}); refusing")

    reason = None
    if version not in (1, STATE_VERSION):
        reason = f"unsupported version {version!r}"
    elif data.get("host") != args.host:
        reason = f"host mismatch ({data.get('host')!r})"
    elif profile_abspath(str(data.get("profilePath", ""))) != profile:
        reason = f"profile mismatch ({data.get('profilePath')!r})"
    elif not isinstance(data.get("managed"), dict):
        reason = "corrupt (managed section is not an object)"

    if reason:
        if backup:
            backup_state(path, reason)
        state = rebuild_state(
            args.host, manifest, profile, elements, reason, announce=write
        )
        if write:
            write_state(path, state)
        return state, reason

    if version == 1:
        data = migrate_v1_state(data)
        if backup:
            backup_state(path, "v1 -> v2")

    reconcile_state(data, elements)
    if write:
        write_state(path, data)
    return data, "ok"


# --------------------------------------------------------------------------
# Nix actions


def resolve(installable: str, allow_unfree: bool) -> list[str]:
    cmd = ["nix", "build", "--no-link", "--print-out-paths"]
    env = {}
    if allow_unfree:
        cmd.append("--impure")
        env["NIXPKGS_ALLOW_UNFREE"] = "1"
    cmd.append(installable)
    cp = run_stdout(cmd, env)
    if cp.returncode != 0:
        die(f"failed to build {installable}")
    paths = [line.strip() for line in cp.stdout.splitlines() if line.strip()]
    if not paths:
        die(f"{installable} produced no store paths")
    return paths


def profile_add(installables: list[str], allow_unfree: bool, profile: str) -> None:
    cmd = ["nix", "profile", "add"]
    env = {}
    if allow_unfree:
        cmd.append("--impure")
        env["NIXPKGS_ALLOW_UNFREE"] = "1"
    cmd.extend(["--profile", profile, *installables])
    cp = run_live(cmd, env)
    if cp.returncode != 0:
        die(f"nix profile add failed (exit {cp.returncode})")


def profile_remove(names: list[str], profile: str) -> None:
    cp = run_live(["nix", "profile", "remove", "--profile", profile, *names])
    if cp.returncode != 0:
        die(f"nix profile remove failed (exit {cp.returncode})")


def profile_upgrade(names: list[str], allow_unfree: bool, profile: str) -> None:
    cmd = ["nix", "profile", "upgrade"]
    env = {}
    if allow_unfree:
        cmd.append("--impure")
        env["NIXPKGS_ALLOW_UNFREE"] = "1"
    cmd.extend(["--profile", profile, *names])
    cp = run_live(cmd, env)
    if cp.returncode != 0:
        die(f"nix profile upgrade failed (exit {cp.returncode})")


# --------------------------------------------------------------------------
# Legacy
# --------------------------------------------------------------------------


def legacy_elements(host: str, elements: dict) -> list[str]:
    prefix = f"{host}-env"
    return sorted(
        name
        for name in elements
        if name == prefix or name.startswith(prefix + "-") or name == "don-env"
    )


# --------------------------------------------------------------------------
# sync


def declaration_map(manifest: Manifest) -> dict[str, str]:
    """Element name -> installable, rejecting two declarations that share a name."""
    names: dict[str, str] = {}
    for installable in manifest.expanded:
        name = expected_name(installable)
        other = names.get(name)
        if other is not None and other != installable:
            die(f"declared installables '{other}' and '{installable}' both map to element '{name}'")
        names[name] = installable
    return names


def migrate(args, manifest: Manifest, profile: str, elements: dict, path: Path) -> None:
    legacy = legacy_elements(args.host, elements)
    declared = manifest.expanded
    if not declared:
        die("manifest declares no packages; refusing to migrate")

    say(f"legacy element(s) found: {', '.join(legacy)}")
    declared_names = declaration_map(manifest)

    resolved = {
        installable: resolve(installable, manifest.allow_unfree) for installable in declared
    }

    remove = list(legacy)
    for name, installable in declared_names.items():
        element = elements.get(name)
        if element is None or name in legacy:
            continue
        if covers(element, resolved[installable]) and not ref_drift(element, installable):
            continue
        say(
            f"replacing '{name}' (installed from {norm_url(element.get('originalUrl'))})"
            f" with {installable}"
        )
        remove.append(name)

    if args.dry_run:
        say(f"would migrate {', '.join(legacy)} -> {len(declared)} elements")
        for installable in declared:
            say(f"  {expected_name(installable)}  <-  {installable}")
        return

    say(f"migrating {', '.join(legacy)} -> {len(declared)} elements")
    add_list = [
        installable
        for name, installable in declared_names.items()
        if name in remove or elements.get(name) is None
    ]
    start_generation = generation(profile)
    if remove:
        profile_remove(remove, profile)
    try:
        profile_add(add_list, manifest.allow_unfree, profile)
    except DsError:
        say("migration failed while adding packages; the removed element(s) are gone")
        restore = f"nix profile rollback --profile {profile}"
        if start_generation is not None:
            restore += f"   # back to generation {start_generation}"
        say(f"restore the previous profile with: {restore}")
        raise

    after = profile_list(profile)
    managed = {}
    problems = []
    for name, installable in declared_names.items():
        element = after.get(name)
        if element is None:
            problems.append(installable)
            continue
        managed[name] = element_mapping(installable, element, current_locked(installable))

    write_state(path, new_state(args.host, manifest, profile, managed))
    if problems:
        die("profile is missing elements for: " + ", ".join(problems) + " (re-run: ds sync)")
    say(f"migrated to {len(managed)} profile element(s)")


def sync_normal(args, manifest: Manifest, profile: str, elements: dict, path: Path, state: dict) -> None:
    declared = manifest.expanded
    declared_names = declaration_map(manifest)
    managed = state["managed"]
    prune = manifest.prune if args.prune is None else args.prune

    adds: dict[str, str] = {}
    adopts: dict[str, str] = {}
    refreshes: dict[str, str] = {}
    replaces: dict[str, str] = {}
    candidates: dict[str, str] = {}
    skipped = 0

    for name, installable in declared_names.items():
        element = elements.get(name)
        mapping = managed.get(name)
        if element is None:
            adds[name] = installable
        elif mapping is not None and (
            source_identity(element.get("originalUrl")) != source_identity(mapping.get("originalUrl"))
            or mapping.get("installable") != installable
            or not covers(element, mapping.get("storePaths") or [])
        ):
            refreshes[name] = installable
        elif mapping is None:
            if ref_drift(element, installable):
                replaces[name] = installable
            else:
                adopts[name] = installable
        elif args.frozen:
            if not pin_of(installable) and not is_local_source(installable):
                skipped += 1
        elif not pin_of(installable) and not is_local_source(installable):
            candidates[name] = installable

    fingerprints: dict[str, str | None] = {}
    stale: dict[str, str] = {}
    for name, installable in candidates.items():
        latest = locked_fingerprint(expected_original_url(installable))
        fingerprints[name] = latest
        if latest is not None and latest != managed[name].get("locked"):
            stale[name] = installable

    resolve_queue = [
        *adds.values(),
        *adopts.values(),
        *refreshes.values(),
        *replaces.values(),
        *stale.values(),
    ]
    resolved = {
        installable: resolve(installable, manifest.allow_unfree) for installable in resolve_queue
    }

    for name, installable in list(adopts.items()):
        if not covers(elements[name], resolved[installable]):
            del adopts[name]
            refreshes[name] = installable
    for name, installable in stale.items():
        if not covers(elements[name], resolved[installable]):
            refreshes[name] = installable

    extra = sorted(name for name in managed if name not in declared_names)
    removals = []
    left_installed = []
    for name in extra:
        mapping = managed[name]
        if prune:
            element = elements.get(name)
            if element is not None and isinstance(mapping, dict) and source_matches(element, mapping):
                removals.append(name)
            else:
                say(f"warning: not pruning '{name}'; it changed since the last sync")
        else:
            left_installed.append(name)

    if prune and not declared and managed and not args.yes:
        die("manifest declares no packages and prune would remove every managed element; pass --yes to confirm")

    if args.dry_run:
        for name, installable in refreshes.items():
            pin = pin_of(installable)
            if pin:
                say(f"would reinstall {name} at pin {pin} ({installable})")
                continue
            say(
                f"would refresh {name}: {norm_url(elements[name].get('originalUrl'))}"
                f" -> latest ({installable})"
            )
        for name, installable in adds.items():
            say(f"would add {name} <- {installable}")
        for name, installable in replaces.items():
            say(
                f"would replace {name}: {norm_url(elements[name].get('originalUrl'))}"
                f" -> {norm_url(expected_original_url(installable))}"
            )
        for name, installable in adopts.items():
            say(f"would adopt {name} for {installable}")
        for name in left_installed:
            say(f"would leave as ad-hoc: {name}")
        for name in removals:
            say(f"would prune: {name}")
        if not (adds or adopts or replaces or left_installed or removals or refreshes):
            say("profile is already in sync")
        if args.frozen and skipped:
            say(f"note: skipped latest-check for {skipped} unpinned element(s) (--frozen)")
        return

    refresh_names = list(refreshes) + list(replaces)
    if refresh_names:
        say(f"refreshing {len(refresh_names)} element(s): {', '.join(refresh_names)}")
    if removals:
        say(f"pruning {len(removals)} element(s): {', '.join(removals)}")
    remove_names = list(dict.fromkeys([*removals, *refresh_names]))
    if remove_names:
        profile_remove(remove_names, profile)

    add_list = [*refreshes.values(), *replaces.values(), *adds.values()]
    if add_list:
        say(f"adding {len(add_list)} element(s)")
        try:
            profile_add(add_list, manifest.allow_unfree, profile)
        except DsError:
            if remove_names:
                say(f"restore the previous profile with: nix profile rollback --profile {profile}")
            raise

    after = profile_list(profile)
    new_managed = {}
    problems = []
    for name, installable in declared_names.items():
        element = after.get(name)
        if element is None:
            problems.append(installable)
            continue
        previous = None
        if isinstance(managed.get(name), dict):
            previous = managed[name].get("locked")
        locked = current_locked(installable, fingerprints.get(name, previous), probe=not args.frozen)
        new_managed[name] = element_mapping(installable, element, locked)

    write_state(path, new_state(args.host, manifest, profile, new_managed))
    for name in left_installed:
        say(f"left installed as ad-hoc: {name}")
    say(f"sync complete: {len(new_managed)} managed element(s)")
    if problems:
        die("could not map elements for: " + ", ".join(problems) + " (re-run: ds sync --rebuild-state)")


def cmd_sync(args) -> None:
    manifest = Manifest(args.manifest)
    profile = profile_abspath(args.profile)
    path = state_path(args.host, profile)
    with FileLock(Path(str(path) + ".lock")):
        elements = profile_list(profile)
        state, _ = load_state(
            args, manifest, profile, elements, path,
            write=not args.dry_run, backup=not args.dry_run,
        )
        if legacy_elements(args.host, elements):
            migrate(args, manifest, profile, elements, path)
            return
        sync_normal(args, manifest, profile, elements, path, state)


# --------------------------------------------------------------------------
# update


def select_targets(targets: list[str], manifest: Manifest, state: dict) -> list[str]:
    index: dict[str, set[str]] = {}
    for installable, raw in zip(manifest.expanded, manifest.raw):
        name = expected_name(installable)
        for key in {installable, raw, name}:
            index.setdefault(key, set()).add(name)

    selected = []
    for target in targets:
        matches = index.get(target)
        if not matches:
            die(f"target '{target}' is not a declared package (ad-hoc elements are never updated)")
        if len(matches) > 1:
            die(f"target '{target}' is ambiguous: matches {', '.join(sorted(matches))}")
        name = next(iter(matches))
        if name not in state["managed"]:
            die(f"'{target}' is declared but not installed; run: ds sync")
        if name not in selected:
            selected.append(name)
    return selected


def cmd_update(args) -> None:
    manifest = Manifest(args.manifest)
    profile = profile_abspath(args.profile)
    path = state_path(args.host, profile)
    with FileLock(Path(str(path) + ".lock")):
        elements = profile_list(profile)
        state, _ = load_state(
            args, manifest, profile, elements, path,
            write=not args.dry_run, backup=not args.dry_run,
        )

        if legacy_elements(args.host, elements):
            migrate(args, manifest, profile, elements, path)
            if args.dry_run:
                return
            elements = profile_list(profile)
            state, _ = load_state(args, manifest, profile, elements, path, write=True, backup=True)

        if args.targets:
            selected = select_targets(args.targets, manifest, state)
        else:
            selected = [
                name for name, _ in declaration_map(manifest).items() if name in state["managed"]
            ]
            for installable in manifest.expanded:
                if expected_name(installable) not in state["managed"]:
                    say(f"skipping {installable}: not installed (run: ds sync)")

        declared_names = declaration_map(manifest)
        updatable = []
        for name in selected:
            installable = declared_names[name]
            pin = pin_of(installable)
            if pin:
                say(
                    f"warning: {installable} is pinned ({pin});"
                    " nix profile upgrade will not move it"
                )
                continue
            updatable.append(name)

        refreshes = {}
        for name in updatable:
            installable = declared_names[name]
            element = elements.get(name)
            if element is not None and ref_drift(element, installable):
                refreshes[name] = installable

        if not updatable:
            say("nothing to update")
            return

        if args.dry_run:
            for name in updatable:
                installable = declared_names[name]
                if name in refreshes:
                    element = elements[name]
                    say(
                        f"would refresh {name}: {norm_url(element.get('originalUrl'))}"
                        f" -> {norm_url(expected_original_url(installable))}"
                    )
                    continue
                new_paths = resolve(installable, manifest.allow_unfree)
                old_paths = state["managed"][name].get("storePaths") or []
                if set(new_paths) == set(old_paths):
                    say(f"up to date: {name}")
                else:
                    say(
                        f"would update {name}: {describe_store_paths(old_paths)}"
                        f" -> {describe_store_paths(new_paths)}"
                    )
            return

        if refreshes:
            refresh_names = list(refreshes)
            refresh_installables = list(refreshes.values())
            say(f"refreshing {len(refresh_names)} element(s): {', '.join(refresh_names)}")
            profile_remove(refresh_names, profile)
            try:
                profile_add(refresh_installables, manifest.allow_unfree, profile)
            except DsError:
                say(f"restore the previous profile with: nix profile rollback --profile {profile}")
                raise

            elements = profile_list(profile)
            problems = []
            for name, installable in refreshes.items():
                element = elements.get(name)
                if element is None:
                    problems.append(installable)
                    continue
                state["managed"][name] = element_mapping(
                    installable, element, current_locked(installable)
                )
            if problems:
                die(
                    "could not map refreshed element(s) for: "
                    + ", ".join(problems)
                    + " (run: ds sync)"
                )
            write_state(path, state)

        names = [name for name in updatable if name in state["managed"]]

        say(f"upgrading {len(names)} element(s)")
        profile_upgrade(names, manifest.allow_unfree, profile)

        after = profile_list(profile)
        for name in updatable:
            installable = declared_names[name]
            previous = state["managed"][name].get("locked")
            element = after.get(name)
            if element is None:
                say(f"warning: '{name}' disappeared after upgrade; dropping it from state")
                del state["managed"][name]
            else:
                state["managed"][name] = element_mapping(
                    installable, element, current_locked(installable, previous)
                )
        write_state(path, state)
        say(f"updated {len(names)} element(s)")


# --------------------------------------------------------------------------
# list / status


def classify(installable: str, elements: dict, state: dict, legacy: list[str]):
    name = expected_name(installable)
    mapping = state["managed"].get(name)
    element = elements.get(name)
    if (
        mapping is not None
        and mapping.get("installable") == installable
        and element is not None
        and source_matches(element, mapping)
    ):
        if pin_of(installable):
            return "pinned", name, element
        return "managed", name, element

    if element is not None:
        if name in legacy:
            return "legacy", name, element
        if not ref_drift(element, installable):
            return "adopted", name, element
        return "unmanaged", name, element
    if legacy:
        return "legacy", name, None
    return "missing", name, None


def cmd_list(args) -> None:
    manifest = Manifest(args.manifest)
    profile = profile_abspath(args.profile)
    elements = profile_list(profile)
    path = state_path(args.host, profile)
    with FileLock(Path(str(path) + ".lock")):
        state, health = load_state(args, manifest, profile, elements, path, write=False, backup=False)

        legacy = legacy_elements(args.host, elements)
        gen = generation(profile)

        print(f"host:        {args.host}")
        profile_line = profile if gen is None else f"{profile} (generation {gen})"
        print(f"profile:     {profile_line}")
        print(f"manifest:    {manifest.path}")
        print(f"state:       {health} ({path})")
        print(f"prune:       {'true' if manifest.prune else 'false'}")
        print(f"allowUnfree: {'true' if manifest.allow_unfree else 'false'}")
        print()

        if legacy:
            print(f"legacy:      {', '.join(legacy)} (run: ds sync)")
            print()

        rows = []
        for installable in manifest.expanded:
            status, name, element = classify(installable, elements, state, legacy)
            rows.append((status, name, element))
        width = max([len(name) for _, name, _ in rows] + [8])

        print(f"declared ({len(rows)}):")
        for status, name, element in rows:
            version = describe_store_paths((element or {}).get("storePaths") or [])
            store = ((element or {}).get("storePaths") or ["-"])[0]
            print(f"  {status:<9} {name:<{width}} {version:<30} {store}")

        mapped = set(state["managed"])
        mapped.update(expected_name(installable) for installable in manifest.expanded)
        ad_hoc = [name for name in sorted(elements) if name not in mapped and name not in legacy]
        print()
        print(f"ad-hoc ({len(ad_hoc)}):")
        for name in ad_hoc:
            element = elements[name]
            print(
                f"  {name:<{width}} {describe_store_paths(element.get('storePaths') or []):<30}"
                f" {(element.get('storePaths') or ['-'])[0]}"
            )


def cmd_status(args) -> None:
    manifest = Manifest(args.manifest)
    profile = profile_abspath(args.profile)
    elements = profile_list(profile)
    path = state_path(args.host, profile)
    with FileLock(Path(str(path) + ".lock")):
        state, health = load_state(args, manifest, profile, elements, path, write=False, backup=False)

        legacy = legacy_elements(args.host, elements)
        gen = generation(profile)

        counts = {"managed": 0, "pinned": 0, "adopted": 0, "missing": 0, "unmanaged": 0, "legacy": 0}
        for installable in manifest.expanded:
            status, _, _ = classify(installable, elements, state, legacy)
            counts[status] += 1

        mapped = set(state["managed"])
        mapped.update(expected_name(installable) for installable in manifest.expanded)
        ad_hoc = [name for name in elements if name not in mapped and name not in legacy]

        print(f"host:      {args.host}")
        profile_line = profile if gen is None else f"{profile} (generation {gen})"
        print(f"profile:   {profile_line}")
        print(f"manifest:  {manifest.path}")
        print(f"state:     {health}")
        print(f"prune:     {'true' if manifest.prune else 'false'}")
        print(f"declared:  {len(manifest.expanded)}")
        print(f"managed:   {counts['managed']}")
        print(f"missing:   {counts['missing'] + counts['legacy']}")
        print(f"ad-hoc:    {len(ad_hoc)}")
        print(f"legacy:    {', '.join(legacy) if legacy else 'none'}")
        if counts["pinned"]:
            print(f"pinned:    {counts['pinned']}")
        if counts["adopted"]:
            print(f"adopted:   {counts['adopted']}")
        if counts["unmanaged"]:
            print(f"unmanaged: {counts['unmanaged']}")


# --------------------------------------------------------------------------
# CLI


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="ds_profile.py",
        description="Sync declared user-profile packages as one nix profile element each.",
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    def common(sub):
        sub.add_argument("--host", required=True)
        sub.add_argument("--manifest", required=True)
        sub.add_argument("--profile", required=True)
        return sub

    sync = common(subparsers.add_parser("sync", help="install and refresh declared packages"))
    sync.add_argument("--dry-run", action="store_true")
    sync.add_argument("--frozen", action="store_true")
    prune = sync.add_mutually_exclusive_group()
    prune.add_argument("--prune", dest="prune", action="store_true", default=None)
    prune.add_argument("--no-prune", dest="prune", action="store_false")
    sync.add_argument("--rebuild-state", action="store_true")
    sync.add_argument("--yes", "-y", action="store_true")

    update = common(subparsers.add_parser("update", help="upgrade managed elements"))
    update.add_argument("--dry-run", action="store_true")
    update.add_argument("targets", nargs="*")

    common(subparsers.add_parser("list", help="show declared and ad-hoc elements"))
    common(subparsers.add_parser("status", help="show profile counts"))
    return parser


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.command == "sync":
            cmd_sync(args)
        elif args.command == "update":
            cmd_update(args)
        elif args.command == "list":
            cmd_list(args)
        elif args.command == "status":
            cmd_status(args)
    except DsError as exc:
        print(f"ds_profile: error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
