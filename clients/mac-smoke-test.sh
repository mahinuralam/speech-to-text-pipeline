#!/usr/bin/env bash
# End-to-end check from your Mac: reaches the server, checks the key, and
# transcribes a sentence spoken by macOS `say`.
# Usage:  ./clients/mac-smoke-test.sh        (reads clients/stt.env)
set -euo pipefail
cd "$(dirname "$0")"

# Load stt.env, but let variables already set in the environment win.
if [ -f stt.env ]; then
  while IFS='=' read -r name value; do
    case "$name" in ''|\#*) continue ;; esac
    value="${value%\"}"; value="${value#\"}"; value="${value%\'}"; value="${value#\'}"
    [ -z "${!name:-}" ] && export "$name=$value"
  done < stt.env
fi
: "${STT_BASE_URL:?Set STT_BASE_URL (copy stt.env.example to stt.env)}"
: "${STT_API_KEY:?Set STT_API_KEY}"
STT_MODEL="${STT_MODEL:-istupakov/parakeet-tdt-0.6b-v2-onnx}"
ROOT_URL="${STT_BASE_URL%/v1}"
ROOT_URL="${ROOT_URL%/}"

ok()  { printf '  \033[32mOK\033[0m    %s\n' "$1"; }
bad() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; exit 1; }

echo "Server: $ROOT_URL"

curl -fsS --max-time 10 -H "Authorization: Bearer $STT_API_KEY" "$ROOT_URL/health" >/dev/null \
  && ok "server reachable" \
  || bad "cannot reach $ROOT_URL/health (is Tailscale connected on both machines? is the service up?)"

code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$STT_BASE_URL/models")
[ "$code" = 401 ] || [ "$code" = 403 ] && ok "API rejects requests without a key" \
  || echo "  WARN  request without key returned HTTP $code (expected 401): is API_KEY set on the server?"

curl -fsS --max-time 10 -H "Authorization: Bearer $STT_API_KEY" "$STT_BASE_URL/models" | grep -q "$STT_MODEL" \
  && ok "key accepted and $STT_MODEL installed" \
  || bad "key rejected or model $STT_MODEL not installed"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sentence="The quick brown fox jumps over the lazy dog while the server transcribes this test."
say -o "$tmp/sample.wav" --data-format=LEI16@16000 "$sentence"

start=$(python3 -c 'import time; print(time.time())')
text=$(curl -fsS --max-time 120 "$STT_BASE_URL/audio/transcriptions" \
  -H "Authorization: Bearer $STT_API_KEY" \
  -F "file=@$tmp/sample.wav" -F "model=$STT_MODEL" -F "response_format=text") \
  || bad "transcription request failed"
took=$(python3 -c "import time; print(f'{time.time() - $start:.2f}')")

echo "  Said : $sentence"
echo "  Heard: $text"
echo "$text" | grep -qi "brown fox" && ok "transcription correct (${took}s)" || bad "transcription did not match"
