#!/usr/bin/env bash
# Yuyin home server — one-command setup (macOS, or Linux with systemd).
# 余音家里这一端：一条命令装好。
#
#   ./setup.sh            interactive / 一问一答
#   ./setup.sh --yes      accept defaults (AI off, Chinese/English from your system language)
#
# What it does: checks Python + libopus, creates .venv, downloads speech models (~1.3 GB),
# writes server/.env (chmod 600), sets the admin password, installs two background services,
# and prints a QR code to pair your iPhone. Nothing leaves your machine except the model downloads
# and — only if you turn AI on — the text you send to the AI provider you pick.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
YES=0; [ "${1:-}" = "--yes" ] && YES=1
ENVF="$ROOT/server/.env"
PY="$ROOT/.venv/bin/python"

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
ask()  { # ask "question" default -> echoes answer
  local q="$1" d="${2:-}" a
  if [ $YES = 1 ]; then echo "$d"; return; fi
  read -r -p "$q ${d:+[$d] }" a </dev/tty || true
  echo "${a:-$d}"
}
asksecret() {
  local q="$1" a
  read -r -s -p "$q " a </dev/tty || true; echo >&2
  echo "$a"
}

OS="$(uname -s)"
say "1/6  Checking tools / 检查工具"
command -v python3 >/dev/null || { echo "Python 3.10+ is required: https://www.python.org/downloads/"; exit 1; }
python3 - <<'EOF' || { echo "Python 3.10+ is required / 需要 Python 3.10 以上"; exit 1; }
import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)
EOF
if [ "$OS" = Darwin ]; then
  if ! ls /opt/homebrew/lib/libopus.dylib /usr/local/lib/libopus.dylib >/dev/null 2>&1; then
    command -v brew >/dev/null || { echo "Install Homebrew first: https://brew.sh  (then re-run ./setup.sh)"; exit 1; }
    brew install opus
  fi
else
  need=""
  ldconfig -p 2>/dev/null | grep -q libopus.so.0 || need="$need libopus0"
  python3 -c "import ensurepip, venv" 2>/dev/null || need="$need python3-venv"
  command -v bzip2 >/dev/null || need="$need bzip2"
  command -v curl >/dev/null || need="$need curl"
  [ -z "$need" ] || { echo "Install these first, then re-run / 先装这几样再重跑：  sudo apt install -y$need"; exit 1; }
fi
echo "✓ python3, libopus"

say "2/6  Python packages / 安装依赖 (.venv)"
[ -x "$PY" ] || python3 -m venv .venv
"$PY" -m pip install -q --upgrade pip
"$PY" -m pip install -q -r requirements.txt
echo "✓ .venv"

say "3/6  Speech models / 下载语音模型 (~1.3 GB, once)"
./scripts/models.sh

say "4/6  Settings / 设置"
if [ -f "$ENVF" ] && [ "$(ask "server/.env exists. Keep it? (Y/n)" Y)" != "n" ]; then
  echo "✓ keeping server/.env"
else
  case "${LANG:-}" in zh*) dl=zh ;; *) dl=en ;; esac
  lang="$(ask "Language for AI text and server messages — zh / en  (AI 写的文字用中文还是英文)" "$dl")"
  data="$(ask "Where to keep your recordings and database (存数据的文件夹)" "$HOME/yuyin-data")"
  port="$(ask "Port" 4450)"
  echo
  echo "AI analysis (optional). Transcription always runs locally; AI writes the day summary, sparks and insights."
  echo "  1) none        — transcription only, nothing sent anywhere (default)"
  echo "  2) anthropic   — Claude API key (console.anthropic.com)"
  echo "  3) claude-cli  — use the Claude Code app already logged in on this computer"
  echo "  4) openai      — any OpenAI-compatible endpoint (OpenAI, DeepSeek, a local Ollama …)"
  pick="$(ask "Choose 1-4" 1)"
  umask 077
  {
    echo "# Yuyin server settings — written by setup.sh. Keep this file private (it is git-ignored)."
    echo "YUYIN_LANG=$lang"
    echo "YUYIN_DATA=$data"
    echo "YUYIN_PORT=$port"
    echo "YUYIN_MODELS=$ROOT/models"
    case "$pick" in
      2) echo "YUYIN_LLM_PROVIDER=anthropic"
         k="$(asksecret "ANTHROPIC_API_KEY (input hidden):")"; echo "ANTHROPIC_API_KEY=$k"
         echo "YUYIN_LLM_MODEL=$(ask "Model" claude-opus-5-5)" ;;
      3) echo "YUYIN_LLM_PROVIDER=claude-cli"
         echo "YUYIN_LLM_MODEL=$(ask "Model alias for claude -p" sonnet)" ;;
      4) echo "YUYIN_LLM_PROVIDER=openai"
         echo "YUYIN_LLM_URL=$(ask "Chat completions URL" http://127.0.0.1:11434/v1/chat/completions)"
         k="$(asksecret "API key (empty for local models; input hidden):")"; [ -n "$k" ] && echo "YUYIN_LLM_KEY=$k"
         echo "YUYIN_LLM_MODEL=$(ask "Model name" llama3.1)" ;;
      *) echo "YUYIN_LLM_PROVIDER=none" ;;
    esac
  } > "$ENVF"
  chmod 600 "$ENVF"
  echo "✓ server/.env written (chmod 600, git-ignored)"
fi
set -a; . "$ENVF"; set +a
mkdir -p "$YUYIN_DATA"; chmod 700 "$YUYIN_DATA"

if [ ! -f "$YUYIN_DATA/admin_password" ]; then
  if [ $YES = 1 ]; then
    echo "(skipped admin password — run: .venv/bin/python server/yuyin_server.py set-password)"
  else
    echo "Password for the web dashboard (http://<this computer>:${YUYIN_PORT}/admin). 至少 8 位。"
    "$PY" server/yuyin_server.py set-password
  fi
fi

say "5/6  Background services / 后台服务"
if [ "$(ask "Start Yuyin now and on every login? (Y/n)" Y)" != "n" ]; then
  if [ "$OS" = Darwin ]; then
    LA="$HOME/Library/LaunchAgents"; mkdir -p "$LA" "$YUYIN_DATA/logs"
    for svc in asr server; do
      label="local.yuyin.$svc"
      script="$ROOT/$( [ $svc = asr ] && echo asr/server.py || echo server/yuyin_server.py )"
      cat > "$LA/$label.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$PY</string><string>-u</string><string>$script</string></array>
  <key>WorkingDirectory</key><string>$ROOT</string>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$YUYIN_DATA/logs/$svc.log</string>
  <key>StandardErrorPath</key><string>$YUYIN_DATA/logs/$svc.log</string>
</dict></plist>
EOF
      launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
      launchctl bootstrap "gui/$(id -u)" "$LA/$label.plist"
    done
    echo "✓ launchd: local.yuyin.asr, local.yuyin.server  (logs in $YUYIN_DATA/logs/)"
    echo "  Tip: System Settings → Energy → \"Prevent automatic sleeping\" keeps uploads flowing."
  else
    UD="$HOME/.config/systemd/user"; mkdir -p "$UD"
    for svc in asr server; do
      script="$ROOT/$( [ $svc = asr ] && echo asr/server.py || echo server/yuyin_server.py )"
      cat > "$UD/yuyin-$svc.service" <<EOF
[Unit]
Description=Yuyin $svc
[Service]
WorkingDirectory=$ROOT
ExecStart=$PY -u $script
Restart=always
[Install]
WantedBy=default.target
EOF
    done
    systemctl --user daemon-reload
    systemctl --user enable --now yuyin-asr yuyin-server
    echo "✓ systemd --user: yuyin-asr, yuyin-server  (journalctl --user -u yuyin-server -f)"
  fi
  printf "  waiting for the server"
  up=0   # --noproxy: with http_proxy set, a request to 127.0.0.1 would go to the proxy and fail / 设了代理也要直连本机
  for _ in $(seq 1 40); do curl -fs --noproxy '*' "http://127.0.0.1:${YUYIN_PORT}/health" >/dev/null 2>&1 && { up=1; break; }; printf .; sleep 1; done; echo
  [ $up = 1 ] || echo "  The server did not answer within 40 s. Check its log (path printed above). / 服务 40 秒内没有应答，看上面写的日志。"
else
  echo "Run manually in two terminals:  $PY asr/server.py   and   $PY server/yuyin_server.py"
fi

say "6/6  Check & pair your iPhone / 检查并配对手机"
"$PY" server/yuyin_server.py doctor || true
"$PY" server/yuyin_server.py pair
cat <<'EOF'

Next / 接下来：
  • iPhone app:   cd app/ios && ./configure.sh      (builds with your own Apple ID in Xcode)
  • Pendant:      see firmware/README.md            (flash once over USB)
  • New pairing code any time:   .venv/bin/python server/yuyin_server.py pair
  • Away from home? Put the server behind Tailscale or a Cloudflare Tunnel, then pair with that URL:
        .venv/bin/python server/yuyin_server.py pair https://your-tunnel.example.com
EOF
