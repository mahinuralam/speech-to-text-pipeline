#!/usr/bin/env bash
# Manage the speech-to-text service on the server.
#
#   ./scripts/stt.sh up            start (downloads image + model the first time)
#   ./scripts/stt.sh down          stop
#   ./scripts/stt.sh restart       restart
#   ./scripts/stt.sh status        container state, health and loaded models
#   ./scripts/stt.sh logs          follow logs
#   ./scripts/stt.sh test FILE     transcribe an audio file through the API
#   ./scripts/stt.sh info          print the API URL and key for your Mac
#   ./scripts/stt.sh update        pull the newest image and restart
#   ./scripts/stt.sh rotate-key    make a new API key (old one stops working)
#   ./scripts/stt.sh set-password  username/password for visitors coming through Cloudflare
#   ./scripts/stt.sh quick-tunnel on|off   free public https://….trycloudflare.com link
#   ./scripts/stt.sh set-tunnel    named Cloudflare tunnel with your own domain (asks for the token)
#   ./scripts/stt.sh tunnel        public link status (quick or named tunnel)
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "No .env yet. Run ./scripts/setup.sh first." >&2; exit 1; }

env_get() {
  grep -E "^$1=" .env | tail -1 | cut -d= -f2- | sed -e "s/^['\"]//" -e "s/['\"]$//"
}

compose() {
  local files=(-f compose.yaml)
  [ "$(env_get USE_GPU)" = true ] && files+=(-f compose.gpu.yaml)
  [ -n "$(env_get CLOUDFLARE_TUNNEL_TOKEN 2>/dev/null)" ] && files+=(-f compose.tunnel.yaml)
  [ "$(env_get QUICK_TUNNEL 2>/dev/null)" = true ] && files+=(-f compose.quicktunnel.yaml)
  docker compose "${files[@]}" "$@"
}

env_set() {
  local key="$1" value="$2" quoted="$2"
  case "$value" in *'$'*) quoted="'$value'" ;; esac
  grep -vE "^${key}=" .env > .env.new || true
  printf '%s=%s\n' "$key" "$quoted" >> .env.new
  mv .env.new .env
  chmod 600 .env
}

quick_tunnel_url() {
  docker logs stt-quicktunnel 2>&1 | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | tail -1 || true
}

BASE="http://$(env_get BIND_ADDRESS):$(env_get HOST_PORT)"
KEY="$(env_get API_KEY)"
MODEL="$(env_get PRELOAD_MODELS | sed -E 's/^\[ *"([^"]+)".*/\1/')"

wait_healthy() {
  echo "Waiting for the service (first start downloads the image and model, this can take several minutes)..."
  for _ in $(seq 1 120); do
    state=$(docker inspect -f '{{.State.Health.Status}}' speaches 2>/dev/null || echo missing)
    case "$state" in
      healthy) echo "Healthy: $BASE"; return 0 ;;
      unhealthy|missing) ;;
    esac
    if [ "$(docker inspect -f '{{.State.Running}}' speaches 2>/dev/null)" = false ]; then
      echo "Container stopped. Last logs:" >&2
      docker logs --tail 40 speaches >&2
      return 1
    fi
    sleep 5
  done
  echo "Still not healthy after 10 minutes; check ./scripts/stt.sh logs" >&2
  return 1
}

# The model is downloaded at startup but only loaded onto the GPU/CPU on first use
# (20-60 s). Send one short clip so real requests are fast right away.
warm_up() {
  # Every model in PRELOAD_MODELS gets one short request, so it sits on the GPU before real use.
  local models m
  models=$(env_get PRELOAD_MODELS | python3 -c 'import json,sys; print("\n".join(json.loads(sys.stdin.read() or "[]")))')
  for m in $models; do
    printf 'Loading %s (one-time, up to a minute)... ' "$m"
    if curl -fsS --max-time 300 --retry 10 --retry-delay 2 --retry-connrefused "$BASE/v1/audio/transcriptions" \
        -H "Authorization: Bearer $KEY" \
        -F "file=@scripts/warmup.wav" -F "model=${m}" -F "response_format=text" >/dev/null; then
      echo "ready."
    else
      echo "failed; check ./scripts/stt.sh logs" >&2
    fi
  done
}

cmd="${1:-help}"
shift || true

case "$cmd" in
  up)
    compose pull
    compose up -d --remove-orphans
    wait_healthy
    warm_up
    ;;
  down)
    compose down
    ;;
  restart)
    compose up -d --force-recreate
    wait_healthy
    warm_up
    ;;
  status)
    compose ps
    echo
    printf 'Health: '
    curl -fsS -H "Authorization: Bearer $KEY" "$BASE/health" && echo || echo "unreachable at $BASE"
    echo "Installed models:"
    curl -fsS -H "Authorization: Bearer $KEY" "$BASE/v1/models" |
      python3 -c 'import json,sys; [print("  -", m["id"]) for m in json.load(sys.stdin).get("data", [])]' ||
      echo "  (could not list models)"
    ;;
  logs)
    compose logs -f --tail 100
    ;;
  test)
    file="${1:-}"
    [ -n "$file" ] && [ -f "$file" ] || { echo "Usage: $0 test path/to/audio.(wav|mp3|m4a)" >&2; exit 2; }
    echo "Transcribing $file with $MODEL ..."
    start=$(date +%s.%N)
    curl -fsS "$BASE/v1/audio/transcriptions" \
      -H "Authorization: Bearer $KEY" \
      -F "file=@${file}" \
      -F "model=${MODEL}" \
      -F "response_format=text"
    end=$(date +%s.%N)
    echo
    awk -v s="$start" -v e="$end" 'BEGIN {printf "Took %.2f s\n", e - s}'
    ;;
  info)
    cat <<EOF
Through the SSH tunnel (./clients/tunnel.sh on the Mac):
  Transcribe page : $BASE
  API base URL    : $BASE/v1
  API key         : $KEY
  Model           : $MODEL
EOF
    public="$(env_get PUBLIC_URL 2>/dev/null || true)"
    if [ -n "$public" ]; then
      cat <<EOF

Public, through Cloudflare (Access login required for the page):
  Transcribe page : $public
  API base URL    : $public/v1   (same API key)
EOF
    fi
    ;;
  set-tunnel)
    # Asks for the Cloudflare tunnel token and public URL, saves them in .env, restarts.
    echo "Paste the tunnel token from the Cloudflare dashboard (input is hidden), then press Enter."
    echo "Leave it empty to turn the public tunnel OFF."
    read -rs token; echo
    url=""
    if [ -n "$token" ]; then
      read -rp "Public address (e.g. https://stt.example.com): " url
      case "$url" in http*://*) ;; "") ;; *) url="https://$url" ;; esac
    fi
    cp .env ".env.$(date +%Y%m%d%H%M%S).bak"
    env_set CLOUDFLARE_TUNNEL_TOKEN "$token"
    env_set PUBLIC_URL "$url"
    if [ -n "$token" ]; then
      env_set TRUST_CLOUDFLARE_ACCESS true   # Access email login replaces the page password
      env_set QUICK_TUNNEL false
    else
      env_set TRUST_CLOUDFLARE_ACCESS false
    fi
    compose up -d --remove-orphans
    if [ -n "$token" ]; then
      echo "Tunnel starting. Check it with: ./scripts/stt.sh tunnel"
    else
      echo "Public tunnel is off. The service is reachable only through the SSH tunnel."
    fi
    ;;
  set-password)
    # Username + password for visitors coming through Cloudflare. Only a bcrypt hash is stored.
    read -rp "Username [stt]: " user; user="${user:-stt}"
    read -rsp "New password (hidden, 10+ characters): " pw1; echo
    read -rsp "Repeat password: " pw2; echo
    [ "$pw1" = "$pw2" ] || { echo "Passwords don't match." >&2; exit 1; }
    [ "${#pw1}" -ge 10 ] || { echo "Use at least 10 characters." >&2; exit 1; }
    hash=$(printf '%s\n%s\n' "$pw1" "$pw1" | docker run --rm -i caddy:2-alpine caddy hash-password 2>/dev/null | tail -1)
    unset pw1 pw2
    case "$hash" in '$2'*) ;; *) echo "Could not hash the password." >&2; exit 1 ;; esac
    cp .env ".env.$(date +%Y%m%d%H%M%S).bak"
    env_set WEB_USER "$user"
    env_set WEB_PASSWORD_HASH "$hash"
    compose up -d web
    echo "Saved. Visitors through Cloudflare log in as '$user' with that password."
    ;;
  quick-tunnel)
    case "${1:-}" in
      on)
        if ! grep -qE '^WEB_PASSWORD_HASH=.+' .env; then
          echo "Set a password first: ./scripts/stt.sh set-password" >&2
          exit 1
        fi
        env_set QUICK_TUNNEL true
        compose up -d --remove-orphans
        printf 'Waiting for the public address'
        for _ in $(seq 1 30); do
          url=$(quick_tunnel_url); [ -n "$url" ] && break
          printf '.'; sleep 2
        done
        echo
        if [ -n "${url:-}" ]; then
          echo "Public address: $url"
          echo "Login: user '$(env_get WEB_USER)' + your password. The address changes if the tunnel restarts."
        else
          echo "No address yet; check: docker logs stt-quicktunnel" >&2
        fi
        ;;
      off)
        env_set QUICK_TUNNEL false
        compose up -d --remove-orphans
        echo "Quick tunnel off. Only the SSH tunnel works now."
        ;;
      *)
        echo "Usage: $0 quick-tunnel on|off" >&2; exit 2 ;;
    esac
    ;;
  tunnel)
    if [ "$(env_get QUICK_TUNNEL 2>/dev/null)" = true ]; then
      url=$(quick_tunnel_url)
      echo "Quick tunnel: ${url:-starting (no address yet)}"
      echo "Login user: $(env_get WEB_USER)"
    fi
    if [ -z "$(env_get CLOUDFLARE_TUNNEL_TOKEN 2>/dev/null)" ]; then
      [ "$(env_get QUICK_TUNNEL 2>/dev/null)" = true ] && exit 0
      echo "Cloudflare Tunnel is off (CLOUDFLARE_TUNNEL_TOKEN is empty in .env). See docs/cloudflare-tunnel.md."
      exit 0
    fi
    compose ps cloudflared
    echo "Recent tunnel log:"
    docker logs --tail 15 stt-cloudflared 2>&1 | grep -iE "registered|connection|error|unauthorized|failed" || true
    ;;
  update)
    compose pull
    compose up -d --remove-orphans
    wait_healthy
    warm_up
    docker image prune -f >/dev/null
    ;;
  rotate-key)
    cp .env ".env.$(date +%Y%m%d%H%M%S).bak"
    new="stt-$(openssl rand -hex 24)"
    sed -i.tmp -e "s|^API_KEY=.*|API_KEY=${new}|" .env && rm -f .env.tmp
    chmod 600 .env
    compose up -d --force-recreate
    wait_healthy
    warm_up
    echo "New API key: $new"
    echo "Update it in every client (TypeWhisper, Shortcuts, scripts)."
    ;;
  help|-h|--help)
    sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
    ;;
  *)
    echo "Unknown command: $cmd (try: $0 help)" >&2
    exit 2
    ;;
esac
