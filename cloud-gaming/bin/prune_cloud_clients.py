"""Retire only archived cloud client executables no longer mounted by a session."""
import argparse
import fcntl
import json
import os
import re
import subprocess
from pathlib import Path

CLIENT = "LastDay.x86_64"
GAME_MOUNT = "/opt/lastday"
RETIRED = re.compile(r"game-retained-before-[0-9a-f]{7,40}")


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
        if not candidates:
            return
        pinned, sources = mounted_clients()
        pinned.add(inode(live))
        for p in sorted(candidates):
            if inode(p) in pinned or p in sources or any(d in sources for d in p.parents):
                continue
            if apply:
                p.unlink()
            print(f"{'Removed' if apply else 'Would remove'}: {p}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="Delete the listed inactive executables")
    args = parser.parse_args()
    prune(Path.home() / "lastday-cloud", args.apply)
