#!/bin/sh
# Configure and start openGym behind Caddy.
set -eu

cd "$(dirname "$0")/../.."

usage() {
  printf '%s\n' 'Usage: sh deploy/vps/setup.sh [--check] gym.example.com'
}

check_only=0
case "${1:-}" in
  --check) check_only=1; shift ;;
  -h|--help) usage; exit 0 ;;
esac
if [ "$#" -gt 1 ]; then
  usage >&2
  exit 1
fi

DOMAIN="${1:-}"
if [ -z "$DOMAIN" ] && [ "$check_only" -eq 0 ] && [ -t 0 ]; then
  printf 'Domain (e.g. gym.example.com): '
  read -r DOMAIN
fi
DOMAIN=$(printf '%s' "$DOMAIN" | LC_ALL=C tr '[:upper:]' '[:lower:]')
if [ "${#DOMAIN}" -gt 253 ] || ! printf '%s\n' "$DOMAIN" | LC_ALL=C grep -Eq '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$'; then
  echo 'Enter a DNS hostname without a scheme, path or port, e.g. gym.example.com.' >&2
  exit 1
fi

command -v docker >/dev/null 2>&1 || { echo 'Install Docker Engine and the Compose plugin.' >&2; exit 1; }
docker compose version >/dev/null

compose() {
  docker compose -f docker-compose.yml -f deploy/vps/docker-compose.caddy.yml "$@"
}

if [ ! -e .env ]; then
  if [ "$check_only" -eq 1 ]; then
    echo 'Create .env (for example, copy .env.example) and set RP_ID and ORIGIN before checking.' >&2
    exit 1
  fi
  (
    umask 077
    set -C
    cat > .env <<ENV
RP_ID=$DOMAIN
ORIGIN=https://$DOMAIN
WEB_PORT=127.0.0.1:8080
RP_NAME=openGym
# Create your admin profile promptly, then enable INVITE_ONLY=1 and ALLOW_GUEST=0.
FIRST_USER_ADMIN=1
ENV
  )
  echo "Wrote .env for https://$DOMAIN"
fi

if ! compose config --environment | grep -Fxq "RP_ID=$DOMAIN" ||
   ! compose config --environment | grep -Fxq "ORIGIN=https://$DOMAIN"; then
  echo "Set RP_ID=$DOMAIN and ORIGIN=https://$DOMAIN in the effective Compose environment." >&2
  exit 1
fi
compose config --quiet
if [ "$check_only" -eq 1 ]; then
  echo "Compose configuration is valid for https://$DOMAIN."
  exit 0
fi

mkdir -p data
compose pull
compose up -d
echo "Open https://$DOMAIN in Safari once Caddy has issued a certificate."
