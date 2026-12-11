#!/usr/bin/env bash
# Opens a private SSH tunnel from this Mac to the speech-to-text service on the server.
# After it's open, use http://127.0.0.1:8100 (web UI) and http://127.0.0.1:8100/v1 (API).
#
#   ./clients/tunnel.sh          open (runs in the background)
#   ./clients/tunnel.sh status   is it open?
#   ./clients/tunnel.sh stop     close it
#
# Override with environment variables: STT_SSH_HOST (default 130.85.90.126, server 045),
# STT_LOCAL_PORT and STT_REMOTE_PORT (default 8100).
set -euo pipefail

HOST="${STT_SSH_HOST:-130.85.90.126}"
LOCAL_PORT="${STT_LOCAL_PORT:-8100}"
REMOTE_PORT="${STT_REMOTE_PORT:-8100}"
PATTERN="ssh -fN .*-L ${LOCAL_PORT}:127.0.0.1:${REMOTE_PORT} ${HOST}"

case "${1:-start}" in
  start)
    if pgrep -f "$PATTERN" >/dev/null; then
      echo "Tunnel already open: http://127.0.0.1:${LOCAL_PORT}"
      exit 0
    fi
    ssh -fN -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
      -L "${LOCAL_PORT}:127.0.0.1:${REMOTE_PORT}" "$HOST"
    echo "Tunnel open: web UI http://127.0.0.1:${LOCAL_PORT}  API http://127.0.0.1:${LOCAL_PORT}/v1"
    ;;
  status)
    if pgrep -f "$PATTERN" >/dev/null; then echo "open (127.0.0.1:${LOCAL_PORT} -> ${HOST})"; else echo "closed"; exit 1; fi
    ;;
  stop)
    pkill -f "$PATTERN" && echo "Tunnel closed" || echo "No tunnel was open"
    ;;
  *)
    echo "Usage: $0 [start|status|stop]" >&2
    exit 2
    ;;
esac
