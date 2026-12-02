#!/bin/sh
set -eu
APP_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
HOME_CLOUD="$HOME/lastday-cloud"
mkdir -p "$HOME_CLOUD/venv" "$HOME_CLOUD/state/homes"
python3 -m venv "$HOME_CLOUD/venv"
"$HOME_CLOUD/venv/bin/pip" install --disable-pip-version-check -q -r "$APP_DIR/orchestrator/requirements.txt"
"$APP_DIR/bin/ensure_dev_tls.sh" 2>/dev/null || true
mkdir -p "$HOME/.config/systemd/user"
cat > "$HOME/.config/systemd/user/lastday-cloud-orchestrator.service" <<SERVICE
[Unit]
Description=Last Day Cloud orchestrator
After=docker.service network-online.target

[Service]
Type=simple
WorkingDirectory=$APP_DIR
Environment=LD_CLOUD_BIND=0.0.0.0
Environment=LD_CLOUD_PORT=8095
Environment=LD_CLOUD_TLS_PORT=8443
Environment=LD_CLOUD_MAX_SESSIONS=2
# Two sessions share one integrated GPU; keep session threads off the slow
# low-power E-cores (cpu12-13 on the Core Ultra 5 125U) and leave some burst
# headroom over the measured ~1.3 cores steady use per session.
Environment=LD_CLOUD_CPUSET=0-11
Environment=LD_CLOUD_CPUS=3.0
Environment=LD_CLOUD_GAME_DIR=$HOME_CLOUD/game
Environment=LD_CLOUD_STATE_DIR=$HOME_CLOUD/state
Environment=LD_CLOUD_ADMIN_PASSWORD_FILE=$HOME_CLOUD/secrets/admin-password
ExecStart=$HOME_CLOUD/venv/bin/python $APP_DIR/orchestrator/cloud_orchestrator.py
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
SERVICE
if systemctl --user daemon-reload 2>/dev/null; then
  systemctl --user enable --now lastday-cloud-orchestrator.service
else
  echo "systemd --user no está disponible; iniciando proceso directo" >&2
  LD_CLOUD_GAME_DIR="$HOME_CLOUD/game" LD_CLOUD_STATE_DIR="$HOME_CLOUD/state" \
  LD_CLOUD_ADMIN_PASSWORD_FILE="$HOME_CLOUD/secrets/admin-password" \
  nohup "$HOME_CLOUD/venv/bin/python" "$APP_DIR/orchestrator/cloud_orchestrator.py" > "$HOME_CLOUD/orchestrator.log" 2>&1 &
fi
echo "orchestrator installed from $APP_DIR"
