#!/usr/bin/env bash
# Checks that server 045 is ready to run the speech-to-text service.
# Run on the server:  ./scripts/preflight.sh
set -uo pipefail

pass() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; }
warn() { printf '  \033[33mWARN\033[0m  %s\n' "$1"; WARNINGS=$((WARNINGS + 1)); }
fail() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; FAILURES=$((FAILURES + 1)); }
WARNINGS=0
FAILURES=0

echo "== Operating system"
if [ "$(uname -s)" = "Linux" ]; then
  pass "Linux ($(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-unknown}"))"
else
  warn "Not Linux ($(uname -s)). This project targets a Linux server."
fi

echo "== Docker"
if command -v docker >/dev/null 2>&1; then
  pass "docker $(docker --version | awk '{print $3}' | tr -d ,)"
  if docker info >/dev/null 2>&1; then
    pass "docker daemon reachable by $(whoami)"
  else
    fail "cannot talk to the docker daemon (start it, or add $(whoami) to the docker group)"
  fi
  if docker compose version >/dev/null 2>&1; then
    pass "docker compose $(docker compose version --short 2>/dev/null)"
  else
    fail "docker compose plugin missing"
  fi
else
  fail "docker not installed (https://docs.docker.com/engine/install/)"
fi

echo "== GPU (optional)"
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
  nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader |
    while IFS= read -r line; do pass "GPU: $line"; done
  if docker info 2>/dev/null | grep -qi nvidia; then
    pass "NVIDIA Container Toolkit registered with docker"
  else
    warn "NVIDIA Container Toolkit not detected: install it to use the GPU (or run on CPU)"
  fi
else
  warn "no NVIDIA GPU found: the service will run on CPU (Parakeet 0.6B is fine on CPU, just slower)"
fi

echo "== Resources"
free_gb=$(df -Pk . | awk 'NR==2 {printf "%d", $4/1024/1024}')
if [ "${free_gb:-0}" -ge 10 ]; then pass "${free_gb} GB free disk"; else warn "only ${free_gb} GB free disk (need ~10 GB for image + model)"; fi
if [ -r /proc/meminfo ]; then
  mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
  if [ "$mem_gb" -ge 8 ]; then pass "${mem_gb} GB RAM"; else warn "${mem_gb} GB RAM (8 GB+ recommended)"; fi
fi

echo "== Private network"
if command -v tailscale >/dev/null 2>&1; then
  ts_ip=$(tailscale ip -4 2>/dev/null | head -1)
  if [ -n "$ts_ip" ]; then pass "Tailscale up, IP $ts_ip"; else warn "Tailscale installed but not connected (run: sudo tailscale up)"; fi
else
  warn "Tailscale not installed (https://tailscale.com/download/linux); needed to reach the API from your Mac"
fi

echo "== Tools"
for tool in curl openssl; do
  if command -v "$tool" >/dev/null 2>&1; then pass "$tool"; else fail "$tool missing"; fi
done

echo
if [ "$FAILURES" -gt 0 ]; then
  echo "Result: $FAILURES failure(s), $WARNINGS warning(s). Fix the failures before ./scripts/setup.sh."
  exit 1
fi
echo "Result: ready ($WARNINGS warning(s)). Next: ./scripts/setup.sh"
