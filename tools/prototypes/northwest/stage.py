"""Build a disposable, already-imported Last Day preview without editing the game."""

import argparse
import shutil
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
WORK = ROOT / "build/tmp/macizo-terrain3d"


def make_copy(baseline=False, bake_dir=None, ranges_dir=None):
    bake = ranges_dir or bake_dir
    region, mesh = ("mountains", "meshes.res") if ranges_dir else ("northwest", "massif.res")
    if bake is not None:
        for name in ("heights.res", mesh):
            if not (bake / name).is_file():
                raise SystemExit(f"Missing {name}: run the Terrain3D bake first.")
    WORK.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(dir=WORK, prefix="baseline-" if baseline else "preview-"))
    (dest / "build/tmp").mkdir(parents=True)
    for name in ("scripts", "shaders", "tools/debug"):
        shutil.copytree(ROOT / name, dest / name)
    for name in ("addons", "native", "resources", "scenes", "tools/icons", "tools/web"):
        (dest / name).symlink_to(ROOT / name, target_is_directory=True)
    # Keep the same resource paths as an exported game, even when trying an
    # unpublished bake. Never copy into a symlink to the real assets directory.
    src, target = ROOT / "assets", dest / "assets"
    if bake is None:
        target.symlink_to(src, target_is_directory=True)
    else:
        for subdir in ("models", "environment", region):
            target.mkdir()
            for entry in src.iterdir():
                if entry.name != subdir:
                    (target / entry.name).symlink_to(entry, target_is_directory=entry.is_dir())
            src, target = src / subdir, target / subdir
        target.mkdir()
        for name in ("heights.res", mesh):
            shutil.copy2(bake / name, target / name)
        if bake_dir:
            shutil.copy2(src / "collision.res", target / "collision.res")
    for path in ROOT.iterdir():
        if path.suffix in (".mp3", ".import", ".exr"):
            (dest / path.name).symlink_to(path)
    cache = dest / ".godot"
    cache.mkdir()
    (cache / "imported").symlink_to(ROOT / ".godot/imported", target_is_directory=True)
    for name in ("global_script_class_cache.cfg", "uid_cache.bin", "extension_list.cfg"):
        shutil.copy2(ROOT / ".godot" / name, cache / name)
    settings = (ROOT / "project.godot").read_text()
    (dest / "project.godot").write_text(settings.replace("Un dia mas", f"NW-Terrain3D-{dest.name}"))
    if (ROOT / "version.txt").is_file():
        shutil.copy2(ROOT / "version.txt", dest / "version.txt")
    return dest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--baseline", action="store_true", help="Label a control copy of the game")
    group.add_argument("--bake-dir", type=Path, help="Test another Terrain3D output instead of the integrated bake")
    group.add_argument("--ranges-dir", type=Path, help="Test a Ranges.gd bake of the mainland and islands")
    args = parser.parse_args()
    print(make_copy(args.baseline, args.bake_dir, args.ranges_dir))
