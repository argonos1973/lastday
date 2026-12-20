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
# Godot 4.7 can strand the audio mutex if Pulse replaces auto_null during
# playback. Wait for the permanent Selkies sink, not just the Pulse socket.
audio_driver=Dummy
n=0
while [ "$n" -lt 20 ]; do
  if timeout 1 wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -Fq 'node.name = "output"'; then
    export PULSE_SINK=output
    audio_driver=PulseAudio
    break
  fi
  sleep 0.25
  n=$((n + 1))
done
# Without a cursor theme, Godot inherits X11's root X in menus. Selkies
# streams that actual shape; changing it here preserves hidden/captured mode.
if command -v xsetroot >/dev/null 2>&1; then
  xsetroot -display "${DISPLAY:-:20}" -cursor_name left_ptr || :
fi
mkdir -p "$HOME/.config" "$HOME/.local/share" "$HOME/.cache"
cd /opt/lastday
# Godot must create its own framebuffer at the capture size. Maximizing the
# X11 window alone can leave a 720p game in one corner of a 1080p video.
resolution="${DISPLAY_SIZEW:-1600}x${DISPLAY_SIZEH:-900}"
case "${LD_CLOUD_FPS:-}" in
  30|45|60) fps=$LD_CLOUD_FPS ;;
  *) fps=30 ;;
esac
# Godot on llvmpipe emits warnings every frame; unbounded they filled the host disk
# in long sessions and froze the stream. Keep only the tail of the log.
LOG=/tmp/lastday.log
: > "$LOG"
if [ "$audio_driver" = Dummy ]; then
  echo "Last Day: session audio output unavailable; starting without sound" >>"$LOG"
fi
( while :; do
    sleep 120
    sz=$(stat -c%s "$LOG" 2>/dev/null || echo 0)
    if [ "$sz" -gt 20000000 ]; then
      tail -c 4000000 "$LOG" > "$LOG.tmp" 2>/dev/null && cat "$LOG.tmp" > "$LOG" 2>/dev/null
      rm -f "$LOG.tmp"
    fi
  done ) &
# Vulkan Forward Mobile on the Intel iGPU renders the same scene at roughly
# half the GPU/CPU-frame cost of gl_compatibility (measured in the spawn
# village: gpu p95 24 ms vs 53-66 ms with two sessions sharing the chip,
# render_cpu 7 ms vs 17 ms), which is what makes two simultaneous sessions
# viable. Fall back by dropping the two rendering flags if artifacts appear.
exec ./LastDay.x86_64 --resolution "$resolution" --audio-driver "$audio_driver" --rendering-driver vulkan --rendering-method mobile -- --cloud-mode --cloud-fps="$fps" --cloud-render-scale=1.0 --cloud-detail=1.0 --cloud-visibility=1.0 --cloud-vegetation-density=1.0 --cloud-lod-threshold=2.0 --cloud-tree-lod-enter=180 --cloud-tree-lod-exit=260 >>"$LOG" 2>&1
