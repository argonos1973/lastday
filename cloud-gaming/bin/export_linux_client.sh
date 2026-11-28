#!/bin/sh
set -eu
# Export the unmodified Linux client from the game revision, excluding cloud-gaming
# infrastructure commits from the version stamp. This is a normal Linux export;
# it is not a WebAssembly/browser build and it does not alter the game source.
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
cd "$ROOT"
GODOT_BIN="${GODOT_BIN:-$ROOT/work/godot4.7/Godot.app/Contents/MacOS/Godot}"
OUT="${1:-build/linux/LastDay.x86_64}"
GAME_REV="$(git log -1 --format=%h -- . ':(exclude)cloud-gaming')"
printf '%s\n' "$GAME_REV" > version.txt
"$GODOT_BIN" --headless --path "$ROOT" --export-release Linux "$OUT"
tools/install_native.sh build/linux
printf 'exported %s at game revision %s\n' "$OUT" "$GAME_REV"
sha256sum "$OUT"
