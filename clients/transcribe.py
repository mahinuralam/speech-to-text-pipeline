#!/usr/bin/env python3
"""Transcribe audio files with the self-hosted speech-to-text server.

Examples (run on your Mac):
  python3 clients/transcribe.py meeting.m4a
  python3 clients/transcribe.py *.mp3 --out transcripts/
  python3 clients/transcribe.py lecture.mp3 --chunk-minutes 10      # long audio, needs ffmpeg
  python3 clients/transcribe.py clip.wav --format verbose_json      # timestamps, if the model provides them

Settings come from flags, then environment variables, then clients/stt.env:
  STT_BASE_URL  e.g. http://100.x.y.z:8100/v1
  STT_API_KEY   the key from `./scripts/stt.sh info` on the server
  STT_MODEL     defaults to istupakov/parakeet-tdt-0.6b-v2-onnx
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

DEFAULT_MODEL = "istupakov/parakeet-tdt-0.6b-v2-onnx"
EXTENSIONS = {"text": "txt", "json": "json", "verbose_json": "json", "srt": "srt", "vtt": "vtt"}


def load_env_file(path: Path) -> None:
    """Fill os.environ from KEY=VALUE lines, without overriding variables already set."""
    if not path.is_file():
        return
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip("'\""))


def split_audio(src: Path, minutes: float, workdir: Path) -> list[Path]:
    """Split audio into 16 kHz mono WAV chunks with ffmpeg."""
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        sys.exit("--chunk-minutes needs ffmpeg (install with: brew install ffmpeg)")
    pattern = workdir / "chunk_%04d.wav"
    subprocess.run(
        [ffmpeg, "-hide_banner", "-loglevel", "error", "-i", str(src),
         "-ac", "1", "-ar", "16000", "-f", "segment",
         "-segment_time", str(int(minutes * 60)), "-reset_timestamps", "1", str(pattern)],
        check=True,
    )
    chunks = sorted(workdir.glob("chunk_*.wav"))
    if not chunks:
        sys.exit(f"ffmpeg produced no audio from {src}")
    return chunks


def transcribe_file(client, model: str, path: Path, fmt: str) -> str:
    with path.open("rb") as audio:
        result = client.audio.transcriptions.create(model=model, file=audio, response_format=fmt)
    if isinstance(result, str):
        return result
    if fmt == "text":
        return result.text
    return result.model_dump_json(indent=2)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("files", nargs="+", type=Path, help="audio files (wav, mp3, m4a, flac, ogg, ...)")
    parser.add_argument("--base-url", help="API base URL, e.g. http://100.x.y.z:8100/v1")
    parser.add_argument("--api-key", help="API key")
    parser.add_argument("--model", help=f"model id (default {DEFAULT_MODEL})")
    parser.add_argument("--format", default="text", choices=sorted(EXTENSIONS), help="output format (default text)")
    parser.add_argument("--out", type=Path, help="write <name>.<ext> files here instead of printing")
    parser.add_argument("--chunk-minutes", type=float, default=0,
                        help="split long audio into chunks of this many minutes (text format only)")
    parser.add_argument("--env-file", type=Path, default=Path(__file__).with_name("stt.env"))
    args = parser.parse_args()

    load_env_file(args.env_file)
    base_url = args.base_url or os.environ.get("STT_BASE_URL")
    api_key = args.api_key or os.environ.get("STT_API_KEY")
    model = args.model or os.environ.get("STT_MODEL") or DEFAULT_MODEL
    if not base_url or not api_key:
        sys.exit("Set STT_BASE_URL and STT_API_KEY (or copy clients/stt.env.example to clients/stt.env).")
    if args.chunk_minutes and args.format != "text":
        sys.exit("--chunk-minutes only works with --format text")

    try:
        from openai import OpenAI
    except ImportError:
        sys.exit("Install the client library first: python3 -m pip install -r clients/requirements.txt")

    client = OpenAI(base_url=base_url, api_key=api_key, timeout=600)
    if args.out:
        args.out.mkdir(parents=True, exist_ok=True)

    failures = 0
    for src in args.files:
        if not src.is_file():
            print(f"skip: {src} not found", file=sys.stderr)
            failures += 1
            continue
        started = time.monotonic()
        try:
            if args.chunk_minutes:
                with tempfile.TemporaryDirectory() as tmp:
                    parts = split_audio(src, args.chunk_minutes, Path(tmp))
                    texts = []
                    for i, part in enumerate(parts, 1):
                        print(f"  {src.name}: chunk {i}/{len(parts)}", file=sys.stderr)
                        texts.append(transcribe_file(client, model, part, "text").strip())
                    output = " ".join(t for t in texts if t) + "\n"
            else:
                output = transcribe_file(client, model, src, args.format)
        except Exception as exc:  # network errors, 401, 413, server errors
            print(f"error: {src}: {exc}", file=sys.stderr)
            if args.format in ("verbose_json", "srt", "vtt") and "500" in str(exc):
                print("hint: Parakeet on this server returns plain text only (no timestamps/subtitles). "
                      "Use --format text or json, or a Whisper model for SRT/VTT.", file=sys.stderr)
            failures += 1
            continue

        took = time.monotonic() - started
        if args.out:
            target = args.out / f"{src.stem}.{EXTENSIONS[args.format]}"
            target.write_text(output if output.endswith("\n") else output + "\n")
            print(f"{src.name} -> {target} ({took:.1f}s)", file=sys.stderr)
        else:
            print(output.rstrip("\n"))
            print(f"[{src.name}: {took:.1f}s]", file=sys.stderr)

    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
