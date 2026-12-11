#!/usr/bin/env bash
# One-time server setup that needs root: Docker Engine + Compose, and the
# NVIDIA Container Toolkit if an NVIDIA GPU is present. Ubuntu/Debian only.
# Run on the server:  sudo ./scripts/install-prereqs.sh
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo $0" >&2; exit 1; }
TARGET_USER="${SUDO_USER:-}"
. /etc/os-release
CODENAME="${UBUNTU_CODENAME:-$VERSION_CODENAME}"

echo "==> Installing Docker Engine from Docker's official repository ($ID $CODENAME)"
if ! command -v docker >/dev/null 2>&1; then
  apt-get update -q
  apt-get install -y -q ca-certificates curl gnupg
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -q
  apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
else
  echo "    Docker already installed: $(docker --version)"
fi
systemctl enable --now docker

if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
  echo "==> Installing NVIDIA Container Toolkit"
  if ! command -v nvidia-ctk >/dev/null 2>&1; then
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey |
      gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
    curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list |
      sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
      > /etc/apt/sources.list.d/nvidia-container-toolkit.list
    apt-get update -q
    apt-get install -y -q nvidia-container-toolkit
  else
    echo "    NVIDIA Container Toolkit already installed"
  fi
  nvidia-ctk runtime configure --runtime=docker
  systemctl restart docker
else
  echo "==> No NVIDIA GPU detected: skipping the NVIDIA Container Toolkit (CPU mode)"
fi

if [ -n "$TARGET_USER" ]; then
  echo "==> Letting $TARGET_USER run docker without sudo"
  # gpasswd resolves users through NSS, so it also works for domain (LDAP/AD) accounts.
  gpasswd -a "$TARGET_USER" docker
fi

echo "==> Verifying"
docker run --rm hello-world >/dev/null && echo "    docker: OK"
if command -v nvidia-ctk >/dev/null 2>&1; then
  docker run --rm --gpus all ubuntu:24.04 nvidia-smi --query-gpu=name --format=csv,noheader &&
    echo "    GPU inside containers: OK"
fi

cat <<EOF

Done. Log out and back in (or run 'newgrp docker') so ${TARGET_USER:-your user} can use docker without sudo.
Next: ./scripts/preflight.sh
EOF
