#!/usr/bin/env bash
# Download the speech models (all from k2-fsa/sherpa-onnx GitHub releases) into ./models.
# ~1.3 GB. Re-running skips what is already there. Add --with-checker for the optional 1.4 GB second-opinion model.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
M="${YUYIN_MODELS:-$ROOT/models}"
REL=https://github.com/k2-fsa/sherpa-onnx/releases/download
mkdir -p "$M" && cd "$M"

get() { # url file
  if [ -s "$2" ]; then return; fi
  echo "↓ $(basename "$2")"
  curl -fL -C - --retry 5 --retry-all-errors --progress-bar -o "$2.part" "$1" && mv "$2.part" "$2"
}
untar() { # url dir-inside-tar target-dir
  if [ -d "$3" ]; then echo "✓ $3"; return; fi
  local f; f="$(basename "$1")"
  get "$1" "$f"
  echo "  unpacking $f"
  tar xjf "$f" && rm -f "$f"
  [ "$2" != "$3" ] && mv "$2" "$3"
  echo "✓ $3"
}

get "$REL/asr-models/silero_vad.onnx" silero_vad.onnx && echo "✓ silero_vad.onnx"
untar "$REL/asr-models/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09.tar.bz2" sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09 sense-voice
untar "$REL/asr-models/sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25.tar.bz2" sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25 qwen3-asr-0.6b-int8
mkdir -p audio-tagging
( cd audio-tagging && untar "$REL/audio-tagging-models/sherpa-onnx-zipformer-small-audio-tagging-2024-04-15.tar.bz2" \
    sherpa-onnx-zipformer-small-audio-tagging-2024-04-15 sherpa-onnx-zipformer-small-audio-tagging-2024-04-15 )
mkdir -p speaker
( cd speaker
  get "$REL/speaker-recongition-models/3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx" eres2net_base_zh.onnx && echo "✓ speaker/eres2net_base_zh.onnx"
  untar "$REL/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2" sherpa-onnx-pyannote-segmentation-3-0 sherpa-onnx-pyannote-segmentation-3-0 )
get "$REL/speech-enhancement-models/gtcrn_simple.onnx" gtcrn_simple.onnx && echo "✓ gtcrn_simple.onnx"
if [ "${1:-}" = "--with-checker" ]; then
  untar "$REL/asr-models/sherpa-onnx-fire-red-asr-large-zh_en-2025-02-16.tar.bz2" sherpa-onnx-fire-red-asr-large-zh_en-2025-02-16 fire-red-asr-large
fi
echo "Models ready in $M"
