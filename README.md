# Yuyin 余音

**A self-hosted AI memory pendant. Your voice never leaves your home.**

[中文说明](README.zh-CN.md)

<p align="center">
  <img src="docs/media/demo-en.gif" width="240" alt="Yuyin on iPhone: the Device, Today, Summary and Settings tabs">
  <img src="docs/media/en-today.jpg" width="240" alt="Today: a narrative timeline with a real quote, what went well and what could improve">
  <img src="docs/media/en-summary.jpg" width="240" alt="Summary: up to three insights, and sparks that expire unless saved">
</p>
<p align="center"><sub>The app's built-in demo day. People and events are made up; nothing here is a real recording.</sub></p>

Yuyin turns a small open-hardware pendant into an all-day personal recorder: it listens, your iPhone relays the audio to **your own computer**, which transcribes it locally, tells you who was speaking, and (optionally) asks an AI to turn the day into a short narrative — what you did, where the stress was, what went well, and the ideas you said out loud.

- **Local first.** Speech-to-text, speaker recognition and sound classification run on your Mac/Linux box (Qwen3-ASR + SenseVoice via [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx)). No cloud account.
- **AI is optional and yours to choose.** None, your own Claude API key, the Claude Code app you're logged into, or any OpenAI-compatible endpoint (including a local Ollama model).
- **Encrypted pendant.** The firmware adds Bluetooth LE Secure Connections and "one pendant, one phone": a nearby stranger can't connect to it and listen in.
- **Bilingual.** The app follows your iPhone language (English / 简体中文); the server writes AI text in the language you pick.

| Device | Today | Summary | Settings |
|---|---|---|---|
| 3D pendant, battery, today's pulse curve, 14-day focus windows | Narrative timeline: what happened, a real quote, went well / could improve, honest gaps | ≤ 3 insights, sparks that expire in 48 h unless saved, Ask AI | Pipeline monitor, rescue pool, data sources, voice, engine |

## How it fits together

```
 pendant ──BLE (encrypted Opus)──▶ iPhone app ──HTTP(S)──▶ your computer
 (XIAO nRF52840)                    queues, uploads,        server/  decode · split · store · API · dashboard
                                    location, Watch HR      asr/     Qwen3-ASR · SenseVoice · speakers · sound tags
                                                            (optional) AI provider for summaries
```

## Quick start

You need: a Mac (Apple Silicon recommended) or a Linux box that stays on, an iPhone (iOS 17+), Xcode, and the pendant hardware.

**1. Home server** (one command, ~10 minutes, downloads ~1.3 GB of models once)

```sh
git clone https://github.com/leemingynng-create/yuyin && cd yuyin
./setup.sh
```

On a fresh Debian/Ubuntu, install the basics first: `sudo apt install -y git python3-venv libopus0 bzip2 curl`.

It asks a few questions (language, where to store data, whether to use AI), installs two background services, and ends by printing a **pairing QR code**.

**2. iPhone app** (builds with your own Apple ID — a free one works)

```sh
cd app/ios && ./configure.sh     # finds your Apple team, writes a private config, opens Xcode
```

Pick your iPhone in Xcode, press ▶. Then scan the QR code from step 1 with the iPhone camera → "Open in Yuyin". Done.

**3. Pendant** — buy or build an Omi DevKit 1 (Seeed XIAO nRF52840 Sense + small LiPo + case), then flash `firmware/prebuilt/yuyin-1.0.4-yy3.uf2`. See [hardware/](hardware/README.md) and [firmware/](firmware/README.md). Open the app, it finds the pendant, iOS asks to pair once.

No pendant yet? Launch the app and long-press **Today** for 1 s to see demo data, or feed a WAV file to your server with `tools/phone_sim.py --wav file.wav`.

## AI options

Set during `./setup.sh`, stored in `server/.env` (never committed):

| `YUYIN_LLM_PROVIDER` | What you need | Notes |
|---|---|---|
| `none` (default) | nothing | Transcripts, timeline, speakers, coverage — no summaries/sparks/insights |
| `anthropic` | `ANTHROPIC_API_KEY` | Claude API, model `YUYIN_LLM_MODEL` (default `claude-opus-5-5`) |
| `claude-cli` | Claude Code installed and logged in | Uses `claude -p` with your existing subscription |
| `openai` | `YUYIN_LLM_URL`, `YUYIN_LLM_KEY`, `YUYIN_LLM_MODEL` | Any OpenAI-compatible API — OpenAI, DeepSeek, or a local Ollama (fully offline) |

Only transcribed **text** of finished segments is sent to the provider you choose; audio never leaves your machine.

## Using it away from home

The phone keeps recording and uploads when it can reach the server. To upload from anywhere, put the server behind [Tailscale](https://tailscale.com) or a [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/), then add that address:
`.venv/bin/python server/yuyin_server.py pair https://your-address` (the app keeps a list and picks whichever answers).

## Privacy & security

- Audio, transcripts, location and heart rate live in your data folder (default `~/yuyin-data`, `chmod 700`). Raw audio is deleted after 30 days by default (Settings → Retention).
- Every API call needs a per-phone token (issued by one-time pairing codes, revocable). The dashboard password is stored as a salted scrypt hash.
- Secrets live only in git-ignored files: `server/.env`, `app/ios/Config.xcconfig`, your data folder.
- **Recording people may require their consent where you live.** Use Yuyin responsibly; it is built for remembering your own day.

See [SECURITY.md](SECURITY.md) to report a vulnerability.

## Repository layout

| Path | What |
|---|---|
| `setup.sh`, `scripts/` | One-command server install, model download |
| `server/` | Home server (`yuyin_server.py`, Python/aiohttp) + web dashboard (`admin/`) |
| `asr/` | Local speech service (sherpa-onnx: Qwen3-ASR, SenseVoice, speaker ID, audio tagging) |
| `app/ios/` | iPhone app (SwiftUI, iOS 17), generated with XcodeGen |
| `firmware/` | Pendant firmware patch on top of Omi Friend v1.0.4 + prebuilt images |
| `hardware/` | Parts list and assembly notes |
| `tools/` | `phone_sim.py` (fake phone), `ble_dfu.py` (flash over Bluetooth) |

## Credits

Built on [Omi](https://github.com/BasedHardware/omi) DevKit hardware and firmware (MIT), [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0), Qwen3-ASR, SenseVoice, Silero VAD, pyannote and 3D-Speaker models. See [NOTICE.md](NOTICE.md).

## License

[MIT](LICENSE) © 2026 Mingyang
