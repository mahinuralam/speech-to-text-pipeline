# speech-to-text-server

Self-hosted English speech-to-text for server 045: **NVIDIA Parakeet TDT 0.6B v2** served by
**[Speaches](https://github.com/speaches-ai/speaches)** in Docker. It gives you:

- an OpenAI-compatible API (`POST /v1/audio/transcriptions`) protected by an API key
- a one-button transcribe page: pick **Parakeet (English)** or **Whisper large-v3-turbo (Bangla)**, click the mic, speak, get text (copied automatically)
- private access from your Mac through an SSH tunnel, with no ports opened to the internet

The full plan, decisions and checklist are in **[PLAN.md](PLAN.md)**.

## Quick start (on server 045)

```bash
./scripts/preflight.sh      # checks Docker, GPU, disk, Tailscale
./scripts/setup.sh --bind 127.0.0.1   # writes .env: GPU/CPU, listen address, new API key
./scripts/stt.sh up         # pulls the image, downloads the model, waits until healthy
./scripts/stt.sh info       # URL + key to use on your Mac
```

## Use it from your Mac

```bash
cp clients/stt.env.example clients/stt.env    # paste the key from `stt.sh info`
./clients/tunnel.sh                           # SSH tunnel to server 045
./clients/mac-smoke-test.sh                   # end-to-end check
python3 -m pip install -r clients/requirements.txt
python3 clients/transcribe.py recording.m4a
```

Or just open http://127.0.0.1:8100 (with the tunnel open), click the mic and speak. You can also use a dictation hotkey (TypeWhisper) or an Apple Shortcut. See
[docs/mac-clients.md](docs/mac-clients.md).

## Project layout

| Path | What it is |
|---|---|
| `compose.yaml`, `compose.gpu.yaml` | Docker services: `speaches` (model on GPU) + `web` (page and API on port 8100) |
| `web/site/index.html` | The one-button transcribe page |
| `web/Caddyfile` | Front end: serves the page, adds the API key for it, forwards `/v1` to Speaches |
| `.env.example` | All settings, documented. `setup.sh` turns it into `.env` |
| `scripts/preflight.sh` | Server readiness check |
| `scripts/setup.sh` | Creates `.env` (GPU/CPU, listen address, API key) |
| `scripts/stt.sh` | up / down / status / logs / test / info / update / rotate-key |
| `clients/transcribe.py` | Mac/any-machine CLI: files, batch, long-audio chunking, SRT/JSON |
| `clients/tunnel.sh` | Opens/closes the SSH tunnel from the Mac to server 045 |
| `scripts/install-prereqs.sh` | One-time root setup: Docker + NVIDIA Container Toolkit |
| `clients/mac-smoke-test.sh` | End-to-end test from the Mac using macOS `say` |
| `docs/mac-clients.md` | Web UI, TypeWhisper, Apple Shortcuts, curl, SDK |
| `docs/runbook.md` | Operations and troubleshooting |
| `docs/cloudflare-tunnel.md` | Public link with email login (Cloudflare Tunnel + Access) |
| `compose.tunnel.yaml` | Named Cloudflare tunnel (added when a tunnel token is set) |
| `compose.quicktunnel.yaml` | Free quick tunnel (added when `QUICK_TUNNEL=true`) |
| `PLAN.md` | Full project plan |

## Two models
| Model | Language | API `model` value |
|---|---|---|
| NVIDIA Parakeet TDT 0.6B v2 | English | `istupakov/parakeet-tdt-0.6b-v2-onnx` |
| Whisper large-v3-turbo | Bangla and ~100 others | `deepdml/faster-whisper-large-v3-turbo-ct2` (send `language=bn` for Bangla) |

Both stay loaded on the GPU (about 6.4 GB together) and are listed in `PRELOAD_MODELS`.
Whisper may return junk on silence; the page ignores results with no letters.

## Sharing with people who have no server access

Free quick link with a password (on server 045):

```bash
./scripts/stt.sh set-password
./scripts/stt.sh quick-tunnel on
```

Or a fixed address with email login on your own domain. Both are in
[docs/cloudflare-tunnel.md](docs/cloudflare-tunnel.md). No port is opened on the server.

## Security notes

- The service listens only on `BIND_ADDRESS` (`127.0.0.1` on server 045, reached through the SSH tunnel). Don't change it to `0.0.0.0`.
- The API (`/v1`) requires the key (`/health` is public and only returns OK). The transcribe page needs no login through the SSH tunnel; through Cloudflare it asks for the password from `set-password`.
- `.env` and `clients/stt.env` hold the key and are git-ignored.
