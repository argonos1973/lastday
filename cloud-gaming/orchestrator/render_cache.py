"""Seed a new cloud home from an operator-built, offline Vulkan cache."""
import json
from pathlib import Path
import re
import struct
import tempfile
import zipfile

USERDATA = Path(".local/share/godot/app_userdata/Un dia mas")
FILES = re.compile(r"shader_cache/[A-Za-z0-9_]+/[a-f0-9]{64}/[a-f0-9]{40}\.vulkan\.cache"
                   r"|vulkan/pipelines\.mobile\.[^/]+\.cache")
# Godot 4.7 PipelineCacheHeader on Linux x86-64: magic, data_size, ..., driver_abi.
PIPELINE_HEADER = struct.Struct("<II36xB3x")


def render_key(game, image_id):
    # Exchanging release directories preserves the client's inode. A new
    # executable, driver image or GPU requires another offline warmup.
    info = (game / "LastDay.x86_64").stat()
    gpu = Path("/sys/class/drm/renderD128/device")
    device = [(gpu / key).read_text().strip() for key in ("vendor", "device")] if gpu.exists() else []
    return json.dumps([info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, image_id, device]).encode()


def bake_render_cache(home, output, key):
    """Only called from the isolated, no-save benchmark, never on teardown."""
    root = home / USERDATA
    with zipfile.ZipFile(output, "x") as bundle:
        bundle.comment = key
        for folder in ("shader_cache", "vulkan"):
            for path in (root / folder).rglob("*.cache"):
                name = path.relative_to(root).as_posix()
                if FILES.fullmatch(name) and path.resolve() == path and path.is_file():
                    bundle.write(path, name)
        if not bundle.namelist():
            raise ValueError("No Vulkan caches generated")


def _prepare_pipeline(path):
    # vkGetPipelineCacheData can return fewer bytes than it reserved. Godot
    # hashes the actual payload but saves the whole allocation, then rejects
    # it at startup. Trim only the staged copy, leaving all validation to Godot.
    with path.open("r+b") as cache:
        header = cache.read(PIPELINE_HEADER.size)
        if len(header) != PIPELINE_HEADER.size:
            return False
        magic, size, abi = PIPELINE_HEADER.unpack(header)
        if magic != 869 or abi != 8 or size < 32:
            return False
        end = PIPELINE_HEADER.size + size
        actual = cache.seek(0, 2)
        if actual < end:
            return False
        if actual > end:
            cache.truncate(end)
    return True


def seed_render_cache(home, source, key):
    """Copy validated cache files, never hardlink writable state across slots."""
    root = home / USERDATA
    try:
        with zipfile.ZipFile(source) as bundle:
            files = bundle.infolist()
            if bundle.comment != key or not files or any(
                f.compress_type != zipfile.ZIP_STORED or not FILES.fullmatch(f.filename) for f in files
            ):
                return False
            if sum(f.file_size for f in files) > 256 * 1024 * 1024:
                return False
            root.mkdir(parents=True, exist_ok=True)
            # Check the entire archive (including CRC) before making any of
            # it visible to Godot. Leave an existing home alone.
            with tempfile.TemporaryDirectory(dir=root) as tmp:
                bundle.extractall(tmp)
                for path in (Path(tmp) / "vulkan").glob("*.cache"):
                    if not _prepare_pipeline(path):
                        return False
                dirs = list(Path(tmp).iterdir())
                if any((root / path.name).exists() for path in dirs):
                    return False
                for path in dirs:
                    path.rename(root / path.name)
    except (OSError, zipfile.BadZipFile, RuntimeError, ValueError):
        return False
    return True
