# Runbook: day-to-day operations

All commands run on server 045 from the project folder.

| Task | Command |
|---|---|
| Start | `./scripts/stt.sh up` |
| Stop | `./scripts/stt.sh down` |
| Is it working? | `./scripts/stt.sh status` |
| Logs | `./scripts/stt.sh logs` |
| Test with a file | `./scripts/stt.sh test sample.wav` |
| URL and key for clients | `./scripts/stt.sh info` |
| Update to the newest image | `./scripts/stt.sh update` |
| New API key | `./scripts/stt.sh rotate-key` |
| GPU usage | `watch -n1 nvidia-smi` |

The container restarts automatically after a crash or reboot (`restart: unless-stopped`),
as long as Docker starts on boot: `sudo systemctl enable docker`.

## Troubleshooting

**Mac can't reach the server**
1. Run `tailscale status` on both machines; both must be listed and online.
2. On the server, `./scripts/stt.sh info` shows the address. `BIND_ADDRESS` must be
   the server's current Tailscale IP (`tailscale ip -4`).
3. If Tailscale started after Docker at boot, the port can fail to bind. Fix with
   `./scripts/stt.sh restart`. If it keeps happening, see "Boot order" below.

**401 Unauthorized**: the key in the client doesn't match `API_KEY` in `.env`. Check for a
missing `Bearer ` prefix.

**Container exits right after start**: `./scripts/stt.sh logs`. The usual causes:
- The model download failed (no internet, Hugging Face down). The container exits
  when a model in `PRELOAD_MODELS` can't be fetched. Retry later.
- GPU mode without the NVIDIA Container Toolkit. Install it, or run
  `./scripts/setup.sh --cpu --force`.
- CUDA/driver mismatch. Set `SPEACHES_IMAGE=ghcr.io/speaches-ai/speaches:0.9.0-rc.3-cuda-12.4.1`
  in `.env`, then `./scripts/stt.sh restart`.

**Slow first request**: the model wasn't loaded yet. `STT_MODEL_TTL=-1` keeps it loaded.

**Very long recordings fail or time out**: use client-side chunking:
`python3 clients/transcribe.py long.mp3 --chunk-minutes 10`.

**Wrong words on names or jargon**: Parakeet has no custom-vocabulary option. Try Whisper
large-v3-turbo (see PLAN.md, Phase 7) and compare.

## Boot order (only if the port fails to bind after reboots)

Make Docker wait for Tailscale:

```bash
sudo systemctl edit docker
```
```
[Unit]
After=tailscaled.service
Wants=tailscaled.service
```

## Backups

Only `.env` needs backing up (it holds the API key). The model re-downloads by itself.

## Updating safely

`./scripts/stt.sh update` re-pulls the pinned image tag. To upgrade, set a newer
specific tag in `SPEACHES_IMAGE` (see github.com/speaches-ai/speaches/releases), test it,
then move the pin forward.
