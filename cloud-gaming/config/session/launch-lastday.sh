#!/bin/sh
set -u
# Wait until the virtual X server is accepting clients. The environment is prepared
# by the Selkies entrypoint before the window manager starts this autostart file.
n=0
while [ "$n" -lt 100 ]; do
  if command -v xdpyinfo >/dev/null 2>&1 && xdpyinfo -display "${DISPLAY:-:20}" >/dev/null 2>&1; then
    break
  fi
  n=$((n + 1))
  sleep 0.2
done
mkdir -p "$HOME/.config" "$HOME/.local/share" "$HOME/.cache"
cd /opt/lastday
# Godot writes its user configuration below the isolated home mounted for this session.
# No game arguments are injected: the unmodified client presents its normal menu and
# its official-server button connects to the persistent multiplayer world.
exec ./LastDay.x86_64 -- --cloud-mode 1>&2
