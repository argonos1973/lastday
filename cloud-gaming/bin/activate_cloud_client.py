"""Publish a verified Linux client during a drained maintenance window. No backups."""
import argparse
import ctypes
import fcntl
import hashlib
import json
import os
import re
import stat
import urllib.request
from pathlib import Path

from prune_cloud_clients import CLIENT, inode, mounted_clients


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


def exchange(a: Path, b: Path) -> None:
    libc = ctypes.CDLL(None, use_errno=True)
    # Linux renameat2(AT_FDCWD, a, AT_FDCWD, b, RENAME_EXCHANGE).
    if libc.renameat2(-100, os.fsencode(a), -100, os.fsencode(b), 2):
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))


def activate(root: Path, revision: str, digests: tuple[str, ...]) -> None:
    if not re.fullmatch(r"[0-9a-f]{7,40}", revision) or len(digests) != len(FILES):
        raise ValueError("Invalid revision or incomplete release manifest")
    live, stage = root / "game", root / f"game-next-{revision}"
    with (root / ".release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for d in (live, stage):
            check_layout(d)
        for name, expected in zip(FILES, digests):
            with (stage / name).open("rb") as src:
                if hashlib.file_digest(src, "sha256").hexdigest() != expected:
                    raise ValueError(f"SHA256 mismatch: {name}")
        with urllib.request.urlopen("http://127.0.0.1:8095/api/status", timeout=5) as response:
            status = json.load(response)
        if status["sessions_active"] != 0 or status["queue"] != 0:
            raise RuntimeError("Cloud has active or queued players")
        pinned, sources = mounted_clients()
        for d in (live, stage):
            if inode(d / CLIENT) in pinned or any(s == d or s in d.parents or d in s.parents for s in sources):
                raise RuntimeError(f"Container mount still references {d}")
        exchange(live, stage)
        # A session could have started between the status probe and exchange.
        # Its /opt/lastday can now denote the *displaced* directory. Never
        # break that mount; a drained retry can finish cleanup by exact path.
        pinned, sources = mounted_clients()
        if inode(stage / CLIENT) in pinned or any(s == stage or s in stage.parents or stage in s.parents for s in sources):
            raise RuntimeError(f"New release is live. A mount pins {stage}; clean it after disconnection.")
        # Only the validated, displaced release is here. Never retain old
        # builds, and never recursively delete a directory of unknown content.
        for name in FILES:
            (stage / name).unlink()
        for name in DIRS:
            (stage / name).rmdir()
        stage.rmdir()


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for arg in ("revision", "client_sha256", "native_sha256", "cache_sha256"):
        p.add_argument(arg)
    args = p.parse_args()
    activate(Path.home() / "lastday-cloud", args.revision,
             (args.client_sha256, args.cache_sha256, args.native_sha256, args.native_sha256))
    print(f"Activated {args.revision}; previous client removed.")
