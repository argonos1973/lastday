"""Retire superseded releases and generated QA caches without touching player data."""
import argparse
import fcntl
import json
import os
import re
import stat
import sys
import subprocess
from pathlib import Path

CLIENT = "LastDay.x86_64"
GAME_MOUNT = "/opt/lastday"
RETIRED = re.compile(r"game-retained-before-[0-9a-f]{7,40}")


FILES = (CLIENT, "forest-litter.cache", "liblastday_nav.so", "native/bin/liblastday_nav.so")
DIRS = ("native/bin", "native")


def check_layout(directory: Path) -> None:
    if directory.resolve() != directory or not directory.is_dir():
        raise ValueError(f"Not a release directory: {directory}")
    if {str(p.relative_to(directory)) for p in directory.rglob("*")} != set(FILES + DIRS):
        raise ValueError(f"Unexpected release contents: {directory}")
    for name in FILES:
        path = directory / name
        if not stat.S_ISREG(path.lstat().st_mode) or path.stat().st_size == 0:
            raise ValueError(f"Invalid release file: {path}")
    for name in DIRS:
        if not stat.S_ISDIR((directory / name).lstat().st_mode):
            raise ValueError(f"Invalid directory: {directory / name}")
    if not os.access(directory / CLIENT, os.X_OK):
        raise ValueError(f"Non-executable client: {directory / CLIENT}")


def inode(path: Path) -> str:
    info = path.stat()
    return f"{info.st_dev}:{info.st_ino}"


def mounted_clients() -> tuple[set[str], set[Path]]:
    """Resolve the actual inode: a directory exchange does not move a Docker bind mount."""
    def docker(*args: str) -> str:
        return subprocess.check_output(["docker", *args], text=True, timeout=15).strip()

    ids = docker("ps", "-aq").split()
    pinned = set()
    sources = set()
    for container in json.loads(docker("inspect", *ids)) if ids else []:
        mounts = container["Mounts"]
        sources.update(Path(m["Source"]).resolve() for m in mounts if m["Type"] == "bind")
        if not any(m["Destination"] == GAME_MOUNT for m in mounts):
            continue
        if container["State"]["Status"] not in ("exited", "dead", "created"):
            key = docker("exec", container["Id"], "stat", "-Lc", "%d:%i", f"{GAME_MOUNT}/{CLIENT}")
            if not re.fullmatch(r"\d+:\d+", key):
                raise RuntimeError("Cannot identify the mounted cloud client")
            pinned.add(key)
    return pinned, sources


def release_key(directory: Path) -> str:
    # Directory exchange changes its ctime, but not the files' metadata.
    key = [inode(directory)]
    for name in FILES:
        info = (directory / name).lstat()
        key.append(f"{info.st_dev}:{info.st_ino}:{info.st_size}:{info.st_mtime_ns}:{info.st_ctime_ns}")
    return json.dumps(key)


def bound(directory: Path, sources: set[Path]) -> bool:
    return any(s == directory or s in directory.parents or directory in s.parents for s in sources)


def remove_release(directory: Path, pinned: set[str], sources: set[Path],
                   expected: str, apply: bool) -> bool:
    if bound(directory, sources):
        return False
    check_layout(directory)
    if inode(directory / CLIENT) in pinned or release_key(directory) != expected:
        return False
    if apply:
        for name in FILES:
            (directory / name).unlink()
        for name in DIRS:
            (directory / name).rmdir()
        directory.rmdir()
    print(f"{'Removed' if apply else 'Would remove'}: {directory}")
    return True


# Only generated files in isolated QA homes. Reports, saves and state/homes
# are deliberately outside the candidate set.
QA_CACHES = {
    ".cache/mesa_shader_cache": re.compile(r"index|marker|[a-f0-9]{2}/[a-f0-9]{38,62}"),
    ".local/share/godot/app_userdata/Un dia mas/shader_cache": re.compile(
        r"[A-Za-z0-9_]+/[a-f0-9]{64}/[a-f0-9]{40}\.vulkan\.cache"),
    ".local/share/godot/app_userdata/Un dia mas/vulkan": re.compile(r"pipelines\.[^/]+\.cache"),
}


def prune_qa_caches(root: Path, revision: str, sources: set[Path], apply: bool = False) -> int:
    """Called under .release.lock after activation. Never walk player homes."""
    qa = root / "qa-tirones-lan"
    if not qa.is_dir() or qa.resolve() != qa:
        return 0
    cutoff = (root / "game" / CLIENT).stat().st_mtime_ns
    reclaimed = 0

    def retire(path: Path) -> None:
        nonlocal reclaimed
        info = path.lstat()
        if stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and info.st_mtime_ns < cutoff:
            if apply:
                path.unlink()
            reclaimed += info.st_size

    for case in qa.iterdir():
        if (not case.is_dir() or case.is_symlink() or revision in case.name
                or case.stat().st_mtime_ns >= cutoff or bound(case, sources)):
            continue
        # Names from native-probe, stream and paired network tests.
        if not (re.fullmatch(r"[a-z0-9-]+-[a-f0-9]{7,40}(-[a-z0-9-]+)?", case.name)
                or case.name.startswith(("controls-", "wire-"))):
            continue
        litter = case / "forest-litter.cache"
        if case.name.startswith("bake-") and litter.is_file():
            retire(litter)
        for sub in ("home", "client/home", "server/home"):
            home = case / sub
            if not home.is_dir() or home.resolve() != home:
                continue
            for rel, pattern in QA_CACHES.items():
                cache = home / rel
                if not cache.is_dir() or cache.resolve() != cache:
                    continue
                for folder, _, names in os.walk(cache, topdown=False):
                    for name in names:
                        path = Path(folder) / name
                        if pattern.fullmatch(path.relative_to(cache).as_posix()):
                            retire(path)
                    # Mesa creates hundreds of empty shard directories per test.
                    if apply and not any(Path(folder).iterdir()):
                        Path(folder).rmdir()
    print(f"Old QA cache bytes {'removed' if apply else 'eligible'}: {reclaimed}")
    return reclaimed


def after_activation(root: Path, revision: str, sources: set[Path]) -> None:
    try:
        prune_qa_caches(root, revision, sources, apply=True)
    except OSError as exc:
        print(f"Client is live; QA cleanup incomplete: {exc}", file=sys.stderr)


def prune(root: Path, apply: bool = False) -> None:
    """Fail closed before unlinking if the live tree or a session cannot be identified."""
    if root.resolve() != root:
        raise RuntimeError(f"Expected an absolute, non-symlink release root: {root}")
    with (root / ".release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        live = root / "game" / CLIENT
        if live.resolve() != live or not live.is_file() or not os.access(live, os.X_OK):
            raise RuntimeError("Live client missing or indirect; not pruning")
        candidates = [d / CLIENT for d in root.iterdir() if RETIRED.fullmatch(d.name)
                      and d.is_dir() and not d.is_symlink() and (d / CLIENT).is_file()
                      and not (d / CLIENT).is_symlink()]
        pending = [m for m in root.glob(".displaced-*") if m.is_file() and not m.is_symlink()
                   and re.fullmatch(r"[a-f0-9]{7,40}", m.name.removeprefix(".displaced-"))]
        if not candidates and not pending:
            return
        pinned, sources = mounted_clients()
        pinned.add(inode(live))
        for marker in pending:
            revision = marker.name.removeprefix(".displaced-")
            old = root / f"game-next-{revision}"
            expected = marker.read_text()
            if not old.exists() or expected == release_key(live.parent):
                # If exchange never ran, the old files are still live. The
                # candidate must be left intact for the deployment retry.
                if apply and not old.is_symlink():
                    marker.unlink()
                continue
            try:
                if remove_release(old, pinned, sources, expected, apply) and apply:
                    marker.unlink()
            except ValueError:
                print(f"Skipped changed staging directory: {old}", file=sys.stderr)
        for p in sorted(candidates):
            if inode(p) in pinned or bound(p.parent, sources):
                continue
            try:
                check_layout(p.parent)
            except ValueError:
                # A legacy archive may contain unrelated files. Only retire its executable.
                if apply:
                    p.unlink()
            else:
                remove_release(p.parent, pinned, sources, release_key(p.parent), apply)
                continue
            print(f"{'Removed' if apply else 'Would remove'}: {p}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="Delete the listed inactive executables")
    args = parser.parse_args()
    prune(Path.home() / "lastday-cloud", args.apply)
