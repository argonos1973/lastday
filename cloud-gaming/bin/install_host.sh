#!/bin/sh
set -eu
# Prepares only cloud-gaming prerequisites. It never touches lastday-server,
# Apache, cloudflared, or the published web content.
if ! docker version >/dev/null 2>&1; then
  if sudo -n true 2>/dev/null; then
    sudo -n systemctl start docker.service
  else
    echo "Docker no responde; arranca docker.service manualmente" >&2
    exit 1
  fi
fi
mkdir -p "$HOME/lastday-cloud/game" "$HOME/lastday-cloud/state/homes" "$HOME/lastday-cloud/secrets"
chmod 700 "$HOME/lastday-cloud/secrets"
if [ ! -s "$HOME/lastday-cloud/secrets/admin-password" ]; then
  python3 -c 'import secrets; print(secrets.token_urlsafe(24))' > "$HOME/lastday-cloud/secrets/admin-password"
  chmod 600 "$HOME/lastday-cloud/secrets/admin-password"
  echo "admin password created in $HOME/lastday-cloud/secrets/admin-password"
fi
echo "host prerequisites ok"
