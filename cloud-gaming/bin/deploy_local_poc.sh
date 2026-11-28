#!/bin/sh
set -eu
# Run from the repository on the operator workstation. Installs only the private
# local proof of concept on the Linux host; production web/tunnel config is untouched.
HOST="${1:-sami@192.168.1.23}"
ssh "$HOST" 'mkdir -p "$HOME/lastday-cloud/app" "$HOME/lastday-cloud/state/homes" "$HOME/lastday-cloud/secrets"'
tar -C "$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)" -cf - . | ssh "$HOST" 'tar -C "$HOME/lastday-cloud/app" -xf -'
if [ -d "$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/build/linux/native" ]; then
  tar -C "$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/build/linux" -cf - native liblastday_nav.so 2>/dev/null | ssh "$HOST" 'tar -C "$HOME/lastday-cloud/game" -xf -'
fi
ssh "$HOST" 'set -eu; cd "$HOME/lastday-cloud/app"; ./bin/install_host.sh; ./bin/prepare_runtime.sh /var/www/cronicas/descargas/LastDay-Linux.x86_64; ./bin/install_orchestrator.sh'
echo "local proof of concept installed on $HOST"
