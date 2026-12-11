# Project plan: self-hosted English speech-to-text on server 045

## 1. Goal

Run a lightweight, accurate English speech-to-text model on server 045, entirely on our
own hardware. Expose it as an API and a simple web UI so it can be used from a Mac,
without building a custom app.

**Done means:** from the Mac, a recording sent to the server comes back as text in a few
seconds, through the web UI, a dictation hotkey, and a script. The API rejects requests
without a key, nothing is reachable from the public internet, and the service survives
reboots.

### In scope
- Speech-to-text (English) on server 045, on GPU if available, otherwise CPU
- OpenAI-compatible API protected by an API key
- A one-button transcribe page (mic → text), replacing Speaches' multi-tab UI
- Private access from the Mac over Tailscale
- Ready-made Mac clients: web UI, TypeWhisper dictation, Apple Shortcut, Python CLI
- Operations: start/stop, health, logs, updates, key rotation, troubleshooting

### Out of scope (for now; see Phase 7)
- Chat or LLM models (Qwen, Ollama, Open WebUI)
- Languages other than English
- Public internet access or a custom domain
- Per-user keys, quotas, billing
- A custom-built Mac app

## 2. Key decisions

| Decision | Choice | Why | Alternatives considered |
|---|---|---|---|
| Model | **NVIDIA Parakeet TDT 0.6B v2** (ONNX build `istupakov/parakeet-tdt-0.6b-v2-onnx`) | Top-tier English accuracy for its size, much faster than Whisper, punctuation and capitalization, runs on CPU or GPU | Whisper large-v3-turbo (multilingual, slower); Distil-Whisper small.en (smaller, less accurate); `nvidia/parakeet-unified-en-0.6b` (newer, but not supported by Speaches yet, needs NeMo) |
| Server software | **Speaches** (Docker) | Actively maintained, OpenAI-compatible `/v1/audio/transcriptions`, built-in web UI, API-key support, supports Parakeet natively | whisper.cpp server (not OpenAI-compatible), custom FastAPI + NeMo (more to maintain) |
| Network access | **Tailscale**, service bound to the server's Tailscale IP | Private without opening firewall ports; the web UI has no login, so it must not be public | SSH tunnel (manual each time), public domain + Caddy (needs UI protection) |
| Auth | Single API key in `.env` | Simple, enough for one user | LiteLLM with per-user keys (Phase 7) |
| Mac usage | Existing tools, no custom app | Faster and nothing to maintain | Native Swift app (later, only if needed) |

## 3. Architecture

```
 Mac                                      Server 045
 ┌──────────────────────────┐            ┌──────────────────────────────────────┐
 │ Browser (web UI)         │            │ Docker                               │
 │ TypeWhisper (hotkey)     │  Tailscale │  ┌────────────────────────────────┐  │
 │ Apple Shortcut           │ ─────────▶ │  │ Speaches  :8100 on 100.x.y.z    │  │
 │ clients/transcribe.py    │  (private) │  │  /v1/audio/transcriptions (key)│  │
 │ any OpenAI SDK app       │            │  │  /  web UI (no login)          │  │
 └──────────────────────────┘            │  │  Parakeet TDT 0.6B v2 (ONNX)   │  │
                                         │  └────────────────────────────────┘  │
                                         │  GPU (optional) · HF model cache     │
                                         └──────────────────────────────────────┘
```

## 4. Requirements

**Server 045**
- Linux (Ubuntu 22.04/24.04 recommended), Docker Engine with the Compose plugin
- Optional NVIDIA GPU: a few GB of free VRAM is enough for a 0.6B model. Needs the NVIDIA
  driver and the NVIDIA Container Toolkit.
- About 10 GB free disk (image plus model), 8 GB+ RAM
- Outbound internet for the first image and model download
- Tailscale

**Mac**
- Tailscale on the same account
- Optional: Python 3.9+ (CLI client), ffmpeg (very long files), TypeWhisper

## 5. Phases and tasks

Estimated total: about 1 working day, plus 1–2 days of everyday use for validation.

### Phase 0: Gather facts (15 min)
- [ ] Get SSH access to server 045 and note its OS version
- [ ] Run `nvidia-smi` and record the GPU model, VRAM and driver version (or "no GPU")
- [ ] Decide who uses the service: only you (default) or a team (Phase 7)

**Exit:** hardware known, plan confirmed.

### Phase 1: Prepare the server (30–60 min)
- [ ] Install Docker Engine and the Compose plugin; `sudo systemctl enable --now docker`
- [ ] GPU only: install the NVIDIA Container Toolkit and restart Docker
- [ ] Install Tailscale, run `sudo tailscale up`, note the IP from `tailscale ip -4`
- [ ] Copy this project folder to the server (git, scp or rsync)
- [ ] Run `./scripts/preflight.sh`

**Exit:** preflight shows no FAIL lines.

### Phase 2: Deploy the service (20–40 min, mostly downloads)
- [ ] `./scripts/setup.sh` (auto-detects GPU, binds to the Tailscale IP, creates the API key)
- [ ] Store the API key in your password manager
- [ ] `./scripts/stt.sh up`, then wait for "Healthy"
- [ ] `./scripts/stt.sh status`: the Parakeet model is listed
- [ ] `./scripts/stt.sh test some-recording.wav` returns correct text

**Exit:** the server transcribes a real recording.

### Phase 3: Secure access (20 min)
- [ ] Confirm `BIND_ADDRESS` is the Tailscale IP, not `0.0.0.0`
- [ ] From a device *not* on Tailscale (e.g. a phone on mobile data): port 8100 is unreachable
- [ ] A request without a key returns 401 (`mac-smoke-test.sh` checks this)
- [ ] `.env` has permissions 600 and is not in git
- [ ] Optional: Tailscale ACLs so only your Mac can reach the server's port 8100

**Exit:** only your tailnet can reach the service; the API needs the key.

### Phase 4: Mac clients (30–60 min)
- [ ] Install Tailscale on the Mac; `tailscale status` shows server 045
- [ ] `cp clients/stt.env.example clients/stt.env` and fill in the values from `./scripts/stt.sh info`
- [ ] `./clients/mac-smoke-test.sh` passes
- [ ] Web UI opens at `http://<tailscale-ip>:8100`
- [ ] TypeWhisper set up with the OpenAI-compatible provider; dictate into Notes
- [ ] Apple Shortcut "Transcribe" built and bound to a hotkey (docs/mac-clients.md)
- [ ] `python3 clients/transcribe.py` works on a real file

**Exit:** at least the web UI, one dictation method and the CLI work from the Mac.

### Phase 5: Validate quality and performance (spread over 1–2 days of use)
- [ ] **Accuracy:** transcribe 5–10 of your own typical recordings (meetings, voice notes,
      different mics) and note any recurring errors
- [ ] **Speed:** record seconds of processing per minute of audio, on GPU or CPU
- [ ] **Long audio:** a 30–60 minute file both whole and with `--chunk-minutes 10`; decide
      the default for long files
- [ ] **Formats:** wav, m4a (iPhone/Voice Memos), mp3
- [ ] **Concurrency:** 3–5 requests at once; check response times and GPU/CPU usage
- [ ] **Timestamps:** check whether `--format verbose_json` / `srt` return timestamps with Parakeet
- [ ] Compare against Whisper large-v3-turbo on the hardest 2–3 files (Phase 7 swap)

**Exit:** results noted in a "Results" section below; model choice confirmed or switched.

### Phase 6: Operations (30 min)
- [ ] Reboot the server; the service comes back on its own (if not, see "Boot order" in docs/runbook.md)
- [x] Pin `SPEACHES_IMAGE` to a release tag (done: `0.9.0-rc.3`; the `latest-*` tags are an older build without Parakeet)
- [ ] Back up `.env` somewhere safe
- [ ] Practise `./scripts/stt.sh rotate-key` once and update the Mac clients
- [ ] Optional: monitor `http://<ip>:8100/health` with Uptime Kuma or similar
- [ ] Put the project in git (`.env` and `stt.env` are already ignored)

**Exit:** survives a reboot; you can update, rotate keys and debug from the runbook.

### Phase 7: Optional extensions (pick only what's needed)
| Extension | What it takes |
|---|---|
| **Other languages** | Add `deepdml/faster-whisper-large-v3-turbo-ct2` to `PRELOAD_MODELS`; clients pick it with `model=` |
| **Team access, per-user keys and limits** | LiteLLM in front of Speaches (virtual keys, rate limits, usage logs), still over Tailscale |
| **Public access on a domain** | Caddy for HTTPS plus Cloudflare. Set `ENABLE_UI=false` or protect the UI with a login, because the UI has no auth |
| **Speaker labels (who said what)** | Speaches includes pyannote diarization; test it separately |
| **Real-time streaming dictation** | Speaches has realtime/WebSocket endpoints; test with a streaming client |
| **Custom Mac app** | SwiftUI menu-bar app calling the same API (only if the existing tools fall short) |
| **Newer English model** | `nvidia/parakeet-unified-en-0.6b` once Speaches supports it, or via NeMo |

## 6. Risks and mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| Web UI has no login | Anyone who can reach the port can transcribe | Bind only to the Tailscale IP; never `0.0.0.0`; `ENABLE_UI=false` if ever made public |
| Docker starts before Tailscale at boot | Port fails to bind and the service is unreachable | `restart: unless-stopped` retries; systemd `After=tailscaled.service` (runbook) |
| CUDA image doesn't match the GPU driver | Container fails on GPU | Use the `0.9.0-rc.3-cuda-12.4.1` tag, or CPU mode (`0.9.0-rc.3-cpu`) |
| Model download fails on first start | Container exits | Retry; the model is cached in a Docker volume afterwards |
| Very long audio uses too much memory | Request fails | Client-side chunking (`--chunk-minutes`) |
| Image update breaks something | Outage after an update | Images are pinned; test a new tag before moving the pin |
| English only | Non-English audio comes out wrong | Add Whisper large-v3-turbo as a second model (Phase 7) |
| API key leaks | Others on the tailnet could use the API | `rotate-key`; Tailscale ACLs |

## 7. Open questions
1. Which GPU (if any) does server 045 have? This decides GPU or CPU mode.
2. Typical recording length and source (voice notes, meetings, lectures)?
3. Will anyone besides you use it? If yes, Phase 7 "Team access".
4. Are timestamps or subtitles (SRT) needed, or plain text only?

## 8. Results (deployed 2026-12-10 on server 045)

Access changed from Tailscale to an **SSH tunnel** (`clients/tunnel.sh`): server 045 is a
university machine and SSH access already exists, so no VPN needed to be installed.

| Test | Result | Notes |
|---|---|---|
| Hardware mode (GPU/CPU) | GPU: RTX 5090 32 GB, CUDA 12.9 image, ~3.8 GB VRAM used | Image `0.9.0-rc.3-cuda` |
| Speed (s per audio minute) | ~0.8 s per audio minute (84.5 s clip in 1.1 s incl. upload, ~80x real time) | 5 s clip: 0.2 s |
| Accuracy on own recordings | Synthetic `say` speech: 246/246 words correct, with punctuation | Still to test with real recordings |
| 60-min file whole / chunked | | |
| 5 parallel requests | | |
| Web page | Speaches' multi-tab UI (model dropdown, chat, text-to-speech) replaced by a one-button mic page served by Caddy | Speech-to-text only |
| First request after restart | 55 s before warm-up fix; 1.7 s with automatic warm-up in `stt.sh` | Model loads onto the GPU on first use |
| Timestamps available | No: `verbose_json`, `srt`, `vtt` return HTTP 500 with Parakeet on 0.9.0-rc.3 | Use Whisper if subtitles are needed |
