#!/bin/sh
# Configure and start openGym behind Caddy.
set -eu

cd "$(dirname "$0")/../.."

usage() {
  printf '%s\n' \
    'Usage: sh deploy/vps/setup.sh [--check] gym.example.com' \
    '       sh deploy/vps/setup.sh --owner-invite gym.example.com'
}

mode=start
case "${1:-}" in
  --check) mode=check; shift ;;
  --owner-invite) mode=invite; shift ;;
  -h|--help) usage; exit 0 ;;
esac
if [ "$#" -gt 1 ]; then
  usage >&2
  exit 1
fi

DOMAIN="${1:-}"
if [ -z "$DOMAIN" ] && [ "$mode" = start ] && [ -t 0 ]; then
  printf 'Domain (e.g. gym.example.com): '
  read -r DOMAIN
fi
DOMAIN=$(printf '%s' "$DOMAIN" | LC_ALL=C tr '[:upper:]' '[:lower:]')
invalid_domain() {
  echo 'Enter a DNS hostname without a scheme, path or port, e.g. gym.example.com.' >&2
  exit 1
}
case "$DOMAIN" in
  *[!abcdefghijklmnopqrstuvwxyz0123456789.-]*) invalid_domain ;;
esac
if [ "${#DOMAIN}" -gt 253 ] || ! printf '%s\n' "$DOMAIN" | LC_ALL=C grep -Eq '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$'; then
  invalid_domain
fi

command -v docker >/dev/null 2>&1 || { echo 'Install Docker Engine and the Compose plugin.' >&2; exit 1; }
docker compose version >/dev/null

compose() {
  docker compose -f docker-compose.yml -f deploy/vps/docker-compose.caddy.yml "$@"
}

if [ ! -e .env ]; then
  if [ "$mode" != start ]; then
    echo 'Create .env and set RP_ID and ORIGIN, or run the setup first.' >&2
    exit 1
  fi
  (
    umask 077
    set -C
    cat > .env <<ENV
RP_ID=$DOMAIN
ORIGIN=https://$DOMAIN
RP_NAME=openGym
ENV
  )
  echo "Wrote .env for https://$DOMAIN"
fi

effective_environment=$(compose config --environment)
if ! printf '%s\n' "$effective_environment" | grep -Fxq "RP_ID=$DOMAIN" ||
   ! printf '%s\n' "$effective_environment" | grep -Fxq "ORIGIN=https://$DOMAIN"; then
  echo "Set RP_ID=$DOMAIN and ORIGIN=https://$DOMAIN in the effective Compose environment." >&2
  exit 1
fi
compose config --quiet
case "$mode" in
  check)
    echo "Compose configuration is valid for https://$DOMAIN."
    exit 0 ;;
  invite)
    compose exec -T api node - print < deploy/vps/owner-invite.cjs
    exit 0 ;;
esac

compose pull
if [ ! -e data/db.json ]; then
  (umask 077; mkdir -p data)
  compose run --rm --no-deps -T api node - init < deploy/vps/owner-invite.cjs
fi
compose up -d
echo "Open https://$DOMAIN once Caddy has issued a certificate."
echo "For a new installation, retrieve the one-time owner invite with:"
echo "  sh deploy/vps/setup.sh --owner-invite $DOMAIN"
