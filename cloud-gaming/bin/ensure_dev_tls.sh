#!/usr/bin/env bash
set -euo pipefail
# Create a local self-signed certificate for LAN proof-of-concept HTTPS.
# This is not public PKI and is not used by Apache or Cloudflare.
SECRETS="${LD_CLOUD_SECRETS_DIR:-$HOME/lastday-cloud/secrets}"
HOST_VALUE="${1:-${LD_CLOUD_TLS_HOST:-}}"
mkdir -p "$SECRETS"
if [ -z "$HOST_VALUE" ]; then
  HOST_VALUE=$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.*src \([0-9.]*\).*/\1/p' | head -1)
fi
[ -n "$HOST_VALUE" ] || { echo "no se pudo detectar la IP local" >&2; exit 1; }
case "$HOST_VALUE" in
  *[!0-9.]*) san="DNS:$HOST_VALUE" ;;
  *) san="IP:$HOST_VALUE" ;;
esac
if [ -s "$SECRETS/dev-tls.crt" ] && [ -s "$SECRETS/dev-tls.key" ] && openssl x509 -in "$SECRETS/dev-tls.crt" -noout -checkend 86400 >/dev/null 2>&1; then
  exit 0
fi
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$SECRETS/dev-tls.key" -out "$SECRETS/dev-tls.crt" \
  -days 825 -subj "/CN=$HOST_VALUE" -addext "subjectAltName=$san" >/dev/null 2>&1
chmod 600 "$SECRETS/dev-tls.key"
chmod 644 "$SECRETS/dev-tls.crt"
echo "certificado HTTPS local creado para $HOST_VALUE"
