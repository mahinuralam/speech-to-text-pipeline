# Using the server from your Mac

You don't need to build an app. Pick any of these. All of them need:

- **The SSH tunnel open.** The service on server 045 only listens on the server itself
  (`127.0.0.1:8100`), and your Mac reaches it through your normal SSH login:
  ```bash
  ./clients/tunnel.sh          # open (stays open in the background)
  ./clients/tunnel.sh status   # check
  ./clients/tunnel.sh stop     # close
  ```
  Reopen it after the Mac sleeps, restarts or changes network.
- These values (already filled in for you in `clients/stt.env`):
  - **Base URL**: `http://127.0.0.1:8100/v1`
  - **API key**: `stt-…` (see `clients/stt.env`, or `./scripts/stt.sh info` on the server)
  - **Model**: `istupakov/parakeet-tdt-0.6b-v2-onnx`

Output is plain text or JSON. This Speaches release can't produce timestamps or subtitles
(SRT/VTT) for Parakeet.

## 1. Transcribe page (nothing to install)

Open `http://127.0.0.1:8100` in Chrome or Safari. Pick the model at the top, click the red mic
(or press Space), speak, click again. The text appears below and is copied to the clipboard.
The server adds the API key; the page remembers your model choice.

| Switch | Model | Use for |
|---|---|---|
| **Parakeet TDT 0.6B v2 · English** | `istupakov/parakeet-tdt-0.6b-v2-onnx` | English (fastest, most accurate for English) |
| **Whisper large-v3-turbo · বাংলা** | `deepdml/faster-whisper-large-v3-turbo-ct2` | Bangla (the page always asks Whisper for Bangla, because its auto-detection mistakes Bangla for Hindi) |

Allow microphone access the first time. The page has no login, which is why the service only
listens on the server itself and is reached through your SSH tunnel.

## 2. Dictation anywhere (TypeWhisper or Open Dictation)

Both are open-source Mac dictation apps that can use any OpenAI-compatible server:
press a hotkey, speak, and the text is typed into the app you're in.

1. Install the app (TypeWhisper: github.com/TypeWhisper/typewhisper-mac).
2. In its settings, choose the **OpenAI Compatible** transcription provider.
3. Enter the base URL, API key and model from above.
4. Pick a hotkey and test in Notes.

## 3. Apple Shortcuts (no code, works with a keyboard shortcut)

Create a new Shortcut named "Transcribe" with these actions:

1. **Record Audio**: Start Recording *On Tap*, Finish Recording *On Tap*.
2. **Get Contents of URL**
   - URL: `http://127.0.0.1:8100/v1/audio/transcriptions`
   - Method: **POST**
   - Headers: `Authorization` = `Bearer stt-…your key…`
   - Request Body: **Form**
     - `model` (Text) = `istupakov/parakeet-tdt-0.6b-v2-onnx`
     - `file` (File) = *Recorded Audio*
3. **Get Dictionary Value**: Value for `text` in *Contents of URL*.
4. **Copy to Clipboard**, then **Show Notification** with the text.

In the Shortcut's details, set a keyboard shortcut (for example ⌃⌥Space).

To transcribe files from Finder instead, change step 1 to *Receive Files input from
Quick Actions* and use *Shortcut Input* as the `file` field.

## 4. Command line and scripts

```bash
./clients/tunnel.sh                          # clients/stt.env is already filled in
python3 -m pip install -r clients/requirements.txt
./clients/mac-smoke-test.sh                  # end-to-end check
python3 clients/transcribe.py meeting.m4a
python3 clients/transcribe.py recordings/*.m4a --out transcripts/
python3 clients/transcribe.py lecture.mp3 --chunk-minutes 10   # very long audio (brew install ffmpeg)
```

Plain curl:

```bash
curl http://127.0.0.1:8100/v1/audio/transcriptions \
  -H "Authorization: Bearer stt-…" \
  -F "file=@audio.m4a" \
  -F "model=istupakov/parakeet-tdt-0.6b-v2-onnx"
```

Any program that uses the OpenAI SDK works too. Set `base_url` to the base URL and
`api_key` to your key, then call `audio.transcriptions.create(...)`.
