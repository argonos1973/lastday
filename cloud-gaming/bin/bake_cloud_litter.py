"""Bake an unpublished Linux client's litter with a disposable, offline Vulkan renderer."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile

IMAGE = "ghcr.io/selkies-project/selkies/base:main-ubuntu26.04"
CACHE = "forest-litter.cache"


def bake(game: Path, script: Path) -> None:
    game = game.resolve(strict=True)
    script = script.resolve(strict=True)
    target = game / CACHE
    if game == (Path.home() / "lastday-cloud/game").resolve() or target.exists() or target.is_symlink():
        raise ValueError("Use a staged client without a litter cache")
    if not (game / "LastDay.x86_64").is_file() or not script.is_file():
        raise ValueError("Missing Linux client or BakeCloudLitter.gd")

    # Only the new output directory is writable on the host. HOME, X11 and
    # driver caches live in the container's tmpfs and share its memory limit.
    with tempfile.TemporaryDirectory(dir=game.parent, prefix=".litter-") as tmp:
        cmd = [
            "docker", "run", "--rm", "--init", "--pull=never", "--no-healthcheck",
            "--network=none", "--read-only", "--cap-drop=ALL", "--security-opt=no-new-privileges",
            "--memory=8g", "--memory-swap=8g", "--cpus=3", "--pids-limit=256", "--ulimit=core=0",
            "--user", f"{os.getuid()}:{os.getgid()}", "--device=/dev/dri",
            "--group-add", str(os.stat("/dev/dri/renderD128").st_gid),
            "--tmpfs", "/tmp:rw,nosuid,nodev,mode=1777,size=512m", "-e", "HOME=/tmp",
            "-e", "VK_DRIVER_FILES=/usr/share/vulkan/icd.d/intel_icd.json",
            "--mount", "type=bind,src=/opt/godot,dst=/opt/godot,readonly",
            "--mount", f"type=bind,src={game},dst=/opt/lastday,readonly",
            "--mount", f"type=bind,src={script},dst=/bake.gd,readonly",
            "--mount", f"type=bind,src={tmp},dst=/out", "-w", "/opt/lastday",
            "--entrypoint=/usr/bin/timeout", IMAGE, "-k", "15", "540",
            # Selkies' Xvfb only advertises DRI3 when explicitly given the render node.
            "xvfb-run", "-a", "-s", "-screen 0 1280x720x24 +extension GLX +extension RANDR "
            "+extension RENDER -glamor -dri /dev/dri/renderD128 -nolisten tcp -noreset", "stdbuf", "-oL",
            "/opt/godot/godot", "--main-pack", "/opt/lastday/LastDay.x86_64",
            "--rendering-driver", "vulkan", "--rendering-method", "mobile", "--audio-driver", "Dummy",
            "--script", "/bake.gd", "--", "--cloud-mode", "--client-visuals", "--cloud-detail=1",
            "--cloud-visibility=1", "--cloud-vegetation-density=1", "--cloud-render-scale=1",
            "--cloud-lod-threshold=2", "--cloud-tree-lod-enter=180", "--cloud-tree-lod-exit=260",
            f"--bake-output=/out/{CACHE}",
        ]
        result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(result.stdout, end="")
        result.check_returncode()
        marker = re.search(r"\[LITTER_BAKE\] cells=[1-9]\d* key=([0-9a-f]{64}) result=OK", result.stdout)
        if not marker or not re.search(r"^Vulkan .*Forward Mobile - Using Device .*Intel", result.stdout, re.MULTILINE):
            raise RuntimeError("Missing hardware Vulkan bake")
        if re.search(r"^(?:SCRIPT |SHADER )?ERROR:", result.stdout, re.MULTILINE):
            raise RuntimeError("Godot reported errors during the bake")
        output = Path(tmp) / CACHE
        if output.is_symlink() or not output.is_file() or not 64 < output.stat().st_size <= 128 * 1024**2:
            raise RuntimeError("Unexpected litter cache file")
        with output.open("rb") as src:
            key, checksum = src.read(32), src.read(32)
            if key.hex() != marker[1] or hashlib.file_digest(src, "sha256").digest() != checksum:
                raise RuntimeError("Litter cache key or payload mismatch")
        # Publish without ever overwriting a file created during the bake.
        target.hardlink_to(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game", type=Path)
    parser.add_argument("script", type=Path, help="Path to tools/debug/BakeCloudLitter.gd")
    args = parser.parse_args()
    bake(args.game, args.script)
