"""Publish a verified Linux client during a drained maintenance window. No backups."""
import argparse
import ctypes
import fcntl
import hashlib
import json
import os
import re
import urllib.request
from pathlib import Path

from prune_cloud_clients import (CLIENT, FILES, after_activation, bound, check_layout,
                                 inode, mounted_clients, release_key, remove_release)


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
            if inode(d / CLIENT) in pinned or bound(d, sources):
                raise RuntimeError(f"Container mount still references {d}")
        # Remember the displaced files, never just a game-next name. A later
        # upload can reuse the same staging path while cleanup is pending.
        marker = root / f".displaced-{revision}"
        expected = release_key(live)
        # A previous attempt may have stopped before exchange, or a fresh
        # validated upload may have replaced the old stage at this path.
        if marker.is_file() and not marker.is_symlink():
            if marker.read_text() == release_key(stage):
                raise RuntimeError(f"Staging still holds a displaced release: {stage}")
            marker.unlink()
        with marker.open("x") as record:
            record.write(expected)
        try:
            exchange(live, stage)
        except OSError:
            marker.unlink()
            raise
        # A session could have started between the status probe and exchange.
        # Its /opt/lastday can now denote the *displaced* directory. Never
        # break that mount. The periodic collector retries by file identity.
        pinned, sources = mounted_clients()
        pinned.add(inode(live / CLIENT))
        removed = remove_release(stage, pinned, sources, expected, apply=True)
        if removed:
            marker.unlink()
        after_activation(root, revision, sources)
        if not removed:
            raise RuntimeError(f"New release is live. A mount pins {stage}; cleanup deferred.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for arg in ("revision", "client_sha256", "native_sha256", "cache_sha256"):
        p.add_argument(arg)
    args = p.parse_args()
    activate(Path.home() / "lastday-cloud", args.revision,
             (args.client_sha256, args.cache_sha256, args.native_sha256, args.native_sha256))
    print(f"Activated {args.revision}; previous client removed.")
