"""Reclaim this release's local staging copies and private Godot caches after live QA."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import time


BINARIES = {"client": "LastDay.x86_64", "server": "LastDayServer.x86_64"}
GPU_CACHE = re.compile(
    r"[^/]+/Library/Application Support/Godot/app_userdata/Un dia mas/"
    r"(?:vulkan/pipelines\.[\w.-]+\.cache|shader_cache/\w+/[0-9a-f]{64}/[0-9a-f]{40}\.vulkan\.cache)"
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(root, *args):
    return subprocess.check_output(["git", "-C", root, *args]).decode().strip()


def job(tmp, name):
    require(re.fullmatch(r"[a-zA-Z0-9][\w.-]*", name), f"Not a job name: {name}")
    path = tmp / name
    require(path.resolve(strict=True) == path and path.is_dir() and not (path / ".git").exists()
            and path.stat().st_dev == tmp.stat().st_dev and path.stat().st_uid == os.getuid(),
            f"Not a local staging directory: {path}")
    return path


def read(path):
    require(path.resolve(strict=True) == path and path.is_file(), f"Invalid evidence: {path}")
    return json.loads(path.read_bytes())


def verified(root, release, previous):
    packages = read(release / "packages.json")
    tip = packages["revision"]
    require(re.fullmatch("[0-9a-f]{40}", tip), "Invalid build commit")
    version = tip[:8]
    require(git(root, "rev-parse", "HEAD") == git(root, "rev-parse", "@{upstream}"), "Push pending")
    git(root, "merge-base", "--is-ancestor", tip, "HEAD")
    require(not git(root, "ls-files", "--", "build/tmp"), "Tracked files in scratch space")
    live = read(release / "activated.json")
    prior = read(previous / "activated.json")
    world = read(release / "world-live.json")
    http = read(release / "http-live.json")
    browser = read(release / "browser-live.json")
    require(version == packages["version"] == live["version"] == world["revision"] == http["rev"]
            == browser["rev"] == (root / "version.txt").read_text().strip(), "Release mismatch")
    for role in BINARIES:
        require(live[role] == packages[role]["sha256"] and live["old_" + role] == prior[role],
                f"Wrong release pair: {role}")
    log = (release / "verify-live.log").read_text().splitlines()
    require(world["unit"]["ActiveState"] == "active" and world["errors"] == 0
            and http["websocket"]["status"] == 101 and browser["checks"]
            and log and log[-1] == f"DONE verify {version}",
            "Incomplete live checks")
    return tip, live


def identity(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_nlink,
            info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def inspect_file(tmp, path):
    info = path.lstat()
    require(path.resolve(strict=True) == path and stat.S_ISREG(info.st_mode) and info.st_nlink == 1
            and info.st_dev == tmp.stat().st_dev and info.st_uid == os.getuid(), f"Unsafe file: {path}")
    for parent in path.parents:
        if parent == tmp:
            break
        require(not os.path.lexists(parent / ".git"), f"Nested checkout: {parent}")
    return info


def plan(tmp, release, previous, qa, live, parent):
    cutoff = (release / "activated.json").stat().st_mtime_ns
    files, retained = {}, {}

    def binary(path, digest):
        info = inspect_file(tmp, path)
        with path.open("rb") as stream:
            require(hashlib.file_digest(stream, "sha256").hexdigest() == digest, f"Changed: {path}")
        return info

    for role, name in BINARIES.items():
        for stage, source, key in (("linux-local", release, role), ("prev", previous, "old_" + role)):
            original = source / role / name
            copy = release / stage / role / name
            if not os.path.lexists(copy):
                retained[original] = inspect_file(tmp, original)
                continue
            retained[original] = binary(original, live[key])
            files[copy] = binary(copy, live[key])
    for case in qa:
        manifest = case / "packages.json"
        if manifest.exists():
            private = read(manifest)
            require(private.get("private_only") is True and private["base"] == parent,
                    f"Not a private build for this patch: {case}")
            for role, name in BINARIES.items():
                path = case / "linux-local" / role / name
                if os.path.lexists(path):
                    files[path] = binary(path, private[role]["sha256"])
        # QA homes contain game saves too. Only match the two Godot driver-cache layouts.
        for folder, dirs, names in case.walk():
            if ".git" in dirs or ".git" in names or folder.stat().st_dev != tmp.stat().st_dev:
                dirs.clear()
                continue
            dirs[:] = [d for d in dirs if d not in {".godot", "node_modules", "saves", "reset-backups"}]
            for name in names:
                path = folder / name
                if GPU_CACHE.fullmatch(path.relative_to(case).as_posix()):
                    files[path] = inspect_file(tmp, path)
    require(all(s.st_mtime_ns <= cutoff for s in files.values()), "Scratch files changed after activation")
    return files, retained


def clean(root, current, prior, tests, apply=False):
    tmp = root / "build/tmp"
    require(tmp.resolve(strict=True) == tmp and tmp.stat().st_dev == root.stat().st_dev
            and not any(os.path.lexists(p / ".git") for p in (tmp, tmp.parent)), "Invalid scratch root")
    release, previous = job(tmp, current), job(tmp, prior)
    qa = [job(tmp, name) for name in tests]
    require(len(set((release, previous, *qa))) == 2 + len(qa), "Overlapping job directories")
    tip, live = verified(root, release, previous)
    parent = git(root, "rev-parse", tip + "^")
    if qa:
        patch = subprocess.check_output(["git", "-C", root, "diff", "--binary", parent, tip])
        digest = hashlib.sha256(patch).hexdigest()
        for case in qa:
            require((case / "validation-rev").read_text().strip() == parent
                    and (case / "code.sha256").read_text().split()[0] == digest, f"Unrelated QA: {case}")
    files, retained = plan(tmp, release, previous, qa, live, parent)
    report = dict(version=live["version"], jobs=[current, prior, *tests], files=len(files),
                  copies=[str(p.relative_to(tmp)) for p in files if p.name in BINARIES.values()],
                  kept=[str(p.relative_to(tmp)) for p in retained],
                  allocated=sum(s.st_blocks * 512 for s in files.values()), free_before=shutil.disk_usage(tmp).free)
    if not apply or not files:
        return report

    opened = subprocess.check_output(["lsof", "-nP", "-a", "-u", str(os.getuid()), "-Fn"])
    busy = {os.fsdecode(line[1:]).casefold() for line in opened.splitlines() if line.startswith(b"n")}
    for path, info in (files | retained).items():
        require(str(path).casefold() not in busy and identity(inspect_file(tmp, path)) == identity(info),
                f"Open or changed: {path}")
    require(verified(root, release, previous) == (tip, live), "Release changed during cleanup")
    audit = root / "build/cleanup-audit"
    audit.mkdir(mode=0o700, exist_ok=True)
    require(audit.resolve() == audit, "Indirect audit directory")
    with (audit / f"post-{tip[:8]}-{time.time_ns()}.json").open("x") as receipt:
        for path, info in files.items():
            fd = os.open(path.parent, os.O_DIRECTORY | os.O_NOFOLLOW)
            try:
                found = os.stat(path.name, dir_fd=fd, follow_symlinks=False)
                require(identity(found) == identity(info), f"Replaced: {path}")
                os.unlink(path.name, dir_fd=fd)
            finally:
                os.close(fd)
        report["free_after"] = shutil.disk_usage(tmp).free
        report["recovered"] = report["free_after"] - report["free_before"]
        json.dump(report, receipt, indent=2)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", help="Verified release directory name under build/tmp")
    parser.add_argument("--previous", required=True, help="Previous release with original exports")
    parser.add_argument("--qa", action="append", default=[], help="Private QA job for this patch")
    parser.add_argument("--apply", action="store_true", help="Remove verified temporary files (default: preview)")
    args = parser.parse_args()
    os.umask(0o077)
    repo = Path(__file__).resolve().parents[1]
    lock = os.open(repo / "build/tmp", os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print(json.dumps(clean(repo, args.release, args.previous, args.qa, args.apply), indent=2))
    finally:
        os.close(lock)
