# Server · 家里这一端

`yuyin_server.py` receives audio from the phone, decodes Opus, splits sentences (Silero VAD), sends them to the local `asr` service, stores everything in SQLite, runs the optional AI analysis, and serves the iPhone app plus a web dashboard at `/admin`. The full API is listed at the top of `yuyin_server.py`.

Normally you never touch this folder: `../setup.sh` installs and starts it. Manual run:

```sh
.venv/bin/python asr/server.py            # speech service, 127.0.0.1:4411
.venv/bin/python server/yuyin_server.py   # home server, 0.0.0.0:4450
```

## Commands

```sh
.venv/bin/python server/yuyin_server.py doctor            # check models, libopus, asr, AI, password
.venv/bin/python server/yuyin_server.py pair [URL]        # one-time pairing link + QR code for a phone
.venv/bin/python server/yuyin_server.py set-password      # web dashboard password
```

## Settings (`server/.env`, or real environment variables)

| Variable | Default | Meaning |
|---|---|---|
| `YUYIN_DATA` | `~/yuyin-data` | database, raw audio, tokens, logs |
| `YUYIN_PORT` | `4450` | listen port (all interfaces) |
| `YUYIN_LANG` | `zh` | `zh` or `en`: language of AI text and server messages |
| `YUYIN_MODELS` | `../models` | speech models (from `scripts/models.sh`) |
| `YUYIN_ASR` | `http://127.0.0.1:4411` | speech service |
| `YUYIN_VOICE` | *(empty)* | optional second transcription service used when `asr` is down |
| `YUYIN_LLM_PROVIDER` | `none` (`anthropic` if `ANTHROPIC_API_KEY` is set) | `none` · `anthropic` · `claude-cli` · `openai` |
| `YUYIN_LLM_MODEL` | per provider | e.g. `claude-opus-5-5`, `sonnet`, `llama3.1` |
| `ANTHROPIC_API_KEY` | | for `anthropic` |
| `YUYIN_LLM_URL`, `YUYIN_LLM_KEY` | Ollama on localhost | for `openai` (any OpenAI-compatible `/v1/chat/completions`) |
| `CLAUDE_CODE_OAUTH_TOKEN` | | optional for `claude-cli`; otherwise uses the logged-in Claude Code |
| `YUYIN_LLM_CONCURRENCY` | `2` | parallel AI requests |
| `YUYIN_PUBLIC_URL` | | default address used by `pair` |
| `YUYIN_LIBOPUS` | auto | path to libopus if it isn't found |

Speech service (`asr/server.py`): `ASR_PORT`, `ASR_HOST` (127.0.0.1), `ASR_MODELS`, `ASR_SPEAKERS` (taught voices, default `<data>/speakers`), `ASR_IDLE_S` (unload Qwen3 after idle, 600 s).

## Data

Everything is in `YUYIN_DATA`: `yuyin.db` (SQLite), `chunks/` (raw Opus audio, deleted after the retention period — 30 days by default), `raw/` (JSON backup of uploaded location / heart-rate batches), `token` (master token — the pairing command uses it; keep it private), `admin_password` (scrypt hash), `config.json` (address list, engine, retention, focus rules). Back it up like any personal data.

## Without the app

`../tools/phone_sim.py --wav file.wav` uploads a WAV file exactly like the phone would and prints the transcript — handy for testing a fresh install.
