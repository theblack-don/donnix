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
from urllib.parse import parse_qs, urlsplit

STATE_VERSION = 1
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
GIT_PROVIDERS = {"github", "gitlab", "sourcehut"}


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


def source_matches(element: dict, mapping: dict) -> bool:
    return (
        element.get("originalUrl") == mapping.get("originalUrl")
        and element.get("attrPath") == mapping.get("attrPath")
    )


def ref_drift(element: dict, installable: str) -> bool:
    return norm_url(element.get("originalUrl")) != norm_url(expected_original_url(installable))


def is_locked(installable: str) -> bool:
    query = parse_qs(urlsplit(installable).query)
    return "rev" in query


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


def element_mapping(element: str, data: dict) -> dict:
    return {
        "element": element,
        "originalUrl": data.get("originalUrl"),
        "attrPath": data.get("attrPath"),
        "priority": data.get("priority"),
        "storePaths": list(data.get("storePaths") or []),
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
    for installable in list(managed):
        mapping = managed[installable]
        name = mapping.get("element")
        element = elements.get(name)
        if element is None:
            say(f"state: dropping '{name}' ({installable}); element is no longer installed")
            del managed[installable]
        elif not source_matches(element, mapping):
            say(
                f"warning: element '{name}' changed since the last sync;"
                " leaving it installed and unmanaging it"
            )
            del managed[installable]


def rebuild_state(
    host: str, manifest: Manifest, profile: str, elements: dict, reason: str, *, announce: bool = True
) -> dict:
    if announce:
        say(f"state: rebuilding from the profile ({reason})")
    managed = {}
    used = set()
    for installable in manifest.expanded:
        name = expected_name(installable)
        element = elements.get(name)
        if element is None or name in used:
            continue
        if norm_url(element.get("originalUrl")) != norm_url(expected_original_url(installable)):
            continue
        used.add(name)
        managed[installable] = element_mapping(name, element)
    return new_state(host, manifest, profile, managed)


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
    if version != STATE_VERSION:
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
# Adoption


def find_unmanaged_element(elements: dict, paths: list[str], claimed: set[str]) -> str | None:
    for name in sorted(elements):
        if name in claimed:
            continue
        if covers(elements[name], paths):
            return name
    return None


def find_element_for(elements: dict, paths: list[str], preferred: str, used: set[str]) -> str | None:
    element = elements.get(preferred)
    if element is not None and preferred not in used and covers(element, paths):
        return preferred
    for name in sorted(elements):
        if name in used:
            continue
        if covers(elements[name], paths):
            return name
    return None


def legacy_elements(host: str, elements: dict) -> list[str]:
    prefix = f"{host}-env"
    return sorted(
        name
        for name in elements
        if name == prefix or name.startswith(prefix + "-") or name == "don-env"
    )


# --------------------------------------------------------------------------
# sync


def migrate(args, manifest: Manifest, profile: str, elements: dict, path: Path) -> None:
    legacy = legacy_elements(args.host, elements)
    declared = manifest.expanded
    if not declared:
        die("manifest declares no packages; refusing to migrate")

    say(f"legacy element(s) found: {', '.join(legacy)}")
    resolved = {}
    for installable in declared:
        resolved[installable] = resolve(installable, manifest.allow_unfree)

    names = {}
    for installable in declared:
        name = expected_name(installable)
        other = names.get(name)
        if other is not None and other != installable:
            die(f"declared installables '{other}' and '{installable}' both map to element '{name}'")
        names[name] = installable

    non_legacy = {name: element for name, element in elements.items() if name not in legacy}
    for installable in declared:
        name = expected_name(installable)
        element = non_legacy.get(name)
        if element is not None and not covers(element, resolved[installable]):
            die(
                f"element '{name}' already exists with different store paths;"
                " remove it or declare that exact ref"
            )

    if args.dry_run:
        say(f"would migrate {', '.join(legacy)} -> {len(declared)} elements")
        for installable in declared:
            say(f"  {expected_name(installable)}  <-  {installable}")
        return

    say(f"migrating {', '.join(legacy)} -> {len(declared)} elements")
    start_generation = generation(profile)
    profile_remove(legacy, profile)
    try:
        profile_add(declared, manifest.allow_unfree, profile)
    except DsError:
        say("migration failed while adding packages; the legacy element(s) are already removed")
        restore = f"nix profile rollback --profile {profile}"
        if start_generation is not None:
            restore += f"   # back to generation {start_generation}"
        say(f"restore the previous profile with: {restore}")
        raise

    after = profile_list(profile)
    used = set()
    managed = {}
    problems = []
    for installable in declared:
        name = find_element_for(after, resolved[installable], expected_name(installable), used)
        if name is None:
            problems.append(installable)
            continue
        used.add(name)
        managed[installable] = element_mapping(name, after[name])

    write_state(path, new_state(args.host, manifest, profile, managed))
    if problems:
        die("profile is missing elements for: " + ", ".join(problems) + " (re-run: ds sync)")
    say(f"migrated to {len(managed)} profile element(s)")


def sync_normal(args, manifest: Manifest, profile: str, elements: dict, path: Path, state: dict) -> None:
    declared = manifest.expanded
    declared_set = set(declared)
    managed = state["managed"]
    prune = manifest.prune if args.prune is None else args.prune

    healthy = {}
    resolve_queue = []
    refreshes = {}
    for installable in declared:
        mapping = managed.get(installable)
        name = mapping.get("element") if mapping else None
        element = elements.get(name) if name is not None else None
        if element is None:
            resolve_queue.append(installable)
        elif ref_drift(element, installable):
            refreshes[installable] = name
            resolve_queue.append(installable)
        else:
            healthy[installable] = name

    resolved = {
        installable: resolve(installable, manifest.allow_unfree) for installable in resolve_queue
    }

    claimed = set(healthy.values())
    claimed.update(refreshes.values())
    adopted = {}
    adds = []
    for installable in resolve_queue:
        if installable in refreshes:
            continue
        name = find_unmanaged_element(elements, resolved[installable], claimed)
        if name is not None:
            if ref_drift(elements[name], installable):
                refreshes[installable] = name
                claimed.add(name)
                continue
            adopted[installable] = name
            claimed.add(name)
            continue
        name = expected_name(installable)
        element = elements.get(name)
        if element is not None:
            if name in claimed:
                die(f"declared installables resolve to the same element '{name}'")
            if not covers(element, resolved[installable]):
                die(
                    f"element '{name}' already exists with different store paths;"
                    " remove it or declare that exact ref"
                )
            if ref_drift(element, installable):
                refreshes[installable] = name
                claimed.add(name)
            else:
                adopted[installable] = name
                claimed.add(name)
        else:
            adds.append(installable)

    extra = sorted(installable for installable in managed if installable not in declared_set)
    removals = []
    left_installed = []
    for installable in extra:
        mapping = managed[installable]
        if prune:
            element = elements.get(mapping.get("element"))
            if element is not None and source_matches(element, mapping):
                removals.append(mapping["element"])
            else:
                say(
                    f"warning: not pruning '{mapping.get('element')}';"
                    " it changed since the last sync"
                )
        else:
            left_installed.append(mapping["element"])

    if prune and not declared and managed and not args.yes:
        die("manifest declares no packages and prune would remove every managed element; pass --yes to confirm")

    if args.dry_run:
        for installable, name in refreshes.items():
            say(
                f"would refresh {name}: {norm_url(elements[name].get('originalUrl'))}"
                f" -> {norm_url(expected_original_url(installable))}"
            )
        for installable in adds:
            say(f"would add {expected_name(installable)} <- {installable}")
        for installable, name in adopted.items():
            say(f"would adopt {name} for {installable}")
        for name in left_installed:
            say(f"would leave as ad-hoc: {name}")
        for name in removals:
            say(f"would prune: {name}")
        if not (adds or adopted or left_installed or removals or refreshes):
            say("profile is already in sync")
        return

    refresh_names = list(dict.fromkeys(refreshes.values()))
    if refresh_names:
        say(f"refreshing {len(refresh_names)} element(s): {', '.join(refresh_names)}")
    remove_names = list(removals)
    for name in refresh_names:
        if name not in remove_names:
            remove_names.append(name)

    removed_any = False
    if remove_names:
        if removals:
            say(f"pruning {len(removals)} element(s): {', '.join(removals)}")
        profile_remove(remove_names, profile)
        removed_any = True
    adds.extend(installable for installable in refreshes if installable not in adds)
    if adds:
        say(f"adding {len(adds)} element(s)")
        try:
            profile_add(adds, manifest.allow_unfree, profile)
        except DsError:
            if removed_any:
                say(f"restore the previous profile with: nix profile rollback --profile {profile}")
            raise

    after = profile_list(profile)
    new_managed = {}
    used = set()
    problems = []
    for installable in declared:
        name = None
        if installable in healthy:
            candidate = healthy[installable]
            if after.get(candidate) is not None and candidate not in used:
                name = candidate
        if name is None and installable in resolved:
            name = find_element_for(after, resolved[installable], expected_name(installable), used)
        if name is None:
            mapping = managed.get(installable)
            if mapping and after.get(mapping["element"]) is not None and mapping["element"] not in used:
                name = mapping["element"]
        if name is None:
            problems.append(installable)
            continue
        used.add(name)
        new_managed[installable] = element_mapping(name, after[name])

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
        keys = {installable, raw, expected_name(installable)}
        mapping = state["managed"].get(installable)
        if mapping:
            keys.add(mapping.get("element"))
        for key in keys:
            index.setdefault(key, set()).add(installable)

    selected = []
    for target in targets:
        matches = index.get(target)
        if not matches:
            die(f"target '{target}' is not a declared package (ad-hoc elements are never updated)")
        if len(matches) > 1:
            die(f"target '{target}' is ambiguous: matches {', '.join(sorted(matches))}")
        installable = next(iter(matches))
        if installable not in state["managed"]:
            die(f"'{target}' is declared but not installed; run: ds sync")
        if installable not in selected:
            selected.append(installable)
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
            selected = [installable for installable in manifest.expanded if installable in state["managed"]]
            for installable in manifest.expanded:
                if installable not in state["managed"]:
                    say(f"skipping {installable}: not installed (run: ds sync)")

        updatable = []
        for installable in selected:
            if is_locked(installable):
                say(
                    f"warning: {installable} is pinned with ?rev=;"
                    " nix profile upgrade will not move it"
                )
                continue
            updatable.append(installable)

        refreshes = {}
        for installable in updatable:
            mapping = state["managed"][installable]
            name = mapping.get("element")
            element = elements.get(name)
            if element is not None and ref_drift(element, installable):
                refreshes[installable] = name

        if not updatable:
            say("nothing to update")
            return

        if args.dry_run:
            for installable in updatable:
                mapping = state["managed"][installable]
                name = mapping.get("element")
                if installable in refreshes:
                    element = elements[name]
                    say(
                        f"would refresh {name}: {norm_url(element.get('originalUrl'))}"
                        f" -> {norm_url(expected_original_url(installable))}"
                    )
                    continue
                new_paths = resolve(installable, manifest.allow_unfree)
                old_paths = mapping.get("storePaths") or []
                if set(new_paths) == set(old_paths):
                    say(f"up to date: {name}")
                else:
                    say(
                        f"would update {name}: {describe_store_paths(old_paths)}"
                        f" -> {describe_store_paths(new_paths)}"
                    )
            return

        if refreshes:
            refresh_names = list(dict.fromkeys(refreshes.values()))
            refresh_installables = list(refreshes)
            say(f"refreshing {len(refresh_names)} element(s): {', '.join(refresh_names)}")
            profile_remove(refresh_names, profile)
            try:
                profile_add(refresh_installables, manifest.allow_unfree, profile)
            except DsError:
                say(f"restore the previous profile with: nix profile rollback --profile {profile}")
                raise

            elements = profile_list(profile)
            problems = []
            for installable in refresh_installables:
                name = expected_name(installable)
                element = elements.get(name)
                if element is None:
                    problems.append(installable)
                    continue
                state["managed"][installable] = element_mapping(name, element)
            if problems:
                die(
                    "could not map refreshed element(s) for: "
                    + ", ".join(problems)
                    + " (run: ds sync)"
                )
            write_state(path, state)

        names = []
        for installable in updatable:
            name = state["managed"][installable]["element"]
            if name not in names:
                names.append(name)

        say(f"upgrading {len(names)} element(s)")
        profile_upgrade(names, manifest.allow_unfree, profile)

        after = profile_list(profile)
        for installable in updatable:
            mapping = state["managed"][installable]
            name = mapping["element"]
            element = after.get(name)
            if element is None:
                say(f"warning: '{name}' disappeared after upgrade; dropping it from state")
                del state["managed"][installable]
            else:
                state["managed"][installable] = element_mapping(name, element)
        write_state(path, state)
        say(f"updated {len(names)} element(s)")


# --------------------------------------------------------------------------
# list / status


def classify(installable: str, elements: dict, state: dict, legacy: list[str]):
    mapping = state["managed"].get(installable)
    if mapping:
        name = mapping.get("element")
        element = elements.get(name)
        if element is not None:
            if source_matches(element, mapping):
                return "managed", name, element
            return "unmanaged", name, element

    name = expected_name(installable)
    element = elements.get(name)
    if element is not None:
        if name in legacy:
            return "legacy", name, element
        if norm_url(element.get("originalUrl")) == norm_url(expected_original_url(installable)):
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

        mapped = {mapping.get("element") for mapping in state["managed"].values()}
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

        counts = {"managed": 0, "adopted": 0, "missing": 0, "unmanaged": 0, "legacy": 0}
        for installable in manifest.expanded:
            status, _, _ = classify(installable, elements, state, legacy)
            counts[status] += 1

        mapped = {mapping.get("element") for mapping in state["managed"].values()}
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

    sync = common(subparsers.add_parser("sync", help="install and prune declared packages"))
    sync.add_argument("--dry-run", action="store_true")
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
