#!/usr/bin/env bash
# Creates .env for this server: picks GPU or CPU, the listen address and a new API key.
# Run on the server:  ./scripts/setup.sh [--gpu|--cpu] [--bind IP] [--port N] [--force]
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=auto
BIND=""
PORT=8100
FORCE=false

while [ $# -gt 0 ]; do
  case "$1" in
    --gpu) MODE=gpu ;;
    --cpu) MODE=cpu ;;
    --bind) BIND="$2"; shift ;;
    --port) PORT="$2"; shift ;;
    --force) FORCE=true ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ -f .env ] && [ "$FORCE" != true ]; then
  echo ".env already exists. Re-run with --force to replace it (the API key will change)." >&2
  exit 1
fi

# GPU or CPU
if [ "$MODE" = auto ]; then
  if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1 && docker info 2>/dev/null | grep -qi nvidia; then
    MODE=gpu
  else
    MODE=cpu
  fi
fi
if [ "$MODE" = gpu ]; then
  USE_GPU=true
  IMAGE=ghcr.io/speaches-ai/speaches:0.9.0-rc.3-cuda
else
  USE_GPU=false
  IMAGE=ghcr.io/speaches-ai/speaches:0.9.0-rc.3-cpu
fi

# Listen address: Tailscale IP if available, otherwise localhost only
if [ -z "$BIND" ]; then
  if command -v tailscale >/dev/null 2>&1; then
    BIND=$(tailscale ip -4 2>/dev/null | head -1 || true)
  fi
  BIND=${BIND:-127.0.0.1}
fi
if [ "$BIND" = "0.0.0.0" ]; then
  echo "WARNING: 0.0.0.0 exposes the API and the login-free web UI on every network interface." >&2
fi

# New random API key
if command -v openssl >/dev/null 2>&1; then
  KEY="stt-$(openssl rand -hex 24)"
else
  KEY="stt-$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')"
fi

[ -f .env ] && cp .env ".env.$(date +%Y%m%d%H%M%S).bak"

sed \
  -e "s|^USE_GPU=.*|USE_GPU=${USE_GPU}|" \
  -e "s|^SPEACHES_IMAGE=.*|SPEACHES_IMAGE=${IMAGE}|" \
  -e "s|^BIND_ADDRESS=.*|BIND_ADDRESS=${BIND}|" \
  -e "s|^HOST_PORT=.*|HOST_PORT=${PORT}|" \
  -e "s|^API_KEY=.*|API_KEY=${KEY}|" \
  .env.example > .env
chmod 600 .env

cat <<EOF
Created .env
  Hardware : ${MODE} (${IMAGE})
  API URL  : http://${BIND}:${PORT}/v1
  API key  : ${KEY}

Save the API key in your password manager; you'll enter it on your Mac.
Next: ./scripts/stt.sh up
EOF
