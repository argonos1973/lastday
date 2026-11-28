#!/bin/sh
set -eu
SRC="${1:-/var/www/cronicas/descargas/LastDay-Linux.x86_64}"
DEST="$HOME/lastday-cloud/game"
if [ ! -r "$SRC" ]; then echo "No existe el ejecutable fuente: $SRC" >&2; exit 1; fi
mkdir -p "$DEST"
cp "$SRC" "$DEST/LastDay.x86_64"
chmod 0755 "$DEST/LastDay.x86_64"
printf 'runtime prepared: %s\n' "$DEST/LastDay.x86_64"
sha256sum "$DEST/LastDay.x86_64"
