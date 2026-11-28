#!/bin/sh
set -eu
# Run from the repository on the operator workstation. Installs only the private
# local proof of concept on the Linux host; production web/tunnel config is untouched.
HOST="${1:-sami@192.168.1.23}"
ssh "$HOST" 'mkdir -p "$HOME/lastday-cloud/app" "$HOME/lastday-cloud/state/homes" "$HOME/lastday-cloud/secrets"'
tar -C "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)" -cf - . | ssh "$HOST" 'tar -C "$HOME/lastday-cloud/app" -xf -'
REPO_ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
ssh "$HOST" 'set -eu; cd "$HOME/lastday-cloud/app"; ./bin/install_host.sh; ./bin/install_orchestrator.sh'
if [ -f "$REPO_ROOT/build/linux/LastDay.x86_64" ]; then
  rsync -e ssh --partial -q "$REPO_ROOT/build/linux/LastDay.x86_64" "$HOST":"'$HOME'/lastday-cloud/game/LastDay.x86_64"
  rsync -e ssh -q -r "$REPO_ROOT/build/linux/native" "$HOST":"'$HOME'/lastday-cloud/game/"
else
  echo "build/linux/LastDay.x86_64 no existe; ejecuta bin/export_linux_client.sh" >&2
  exit 1
fi
echo "local proof of concept installed on $HOST"
