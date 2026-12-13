#!/usr/bin/env bash
# 用自架 GPU 語音合成 API（台灣國語主播）產生讀書小幫手語音，存到 assets/voice/<id>.mp3。
# API 說明：~/Documents/GitHub/autoVideo/docs/語音合成API_使用說明.md
#
# 需要環境變數（建議加到 ~/.zshrc，不要寫進任何檔案）：
#   export TTS_API_KEY=...                                    # API Key
#   export TTS_BASE=https://<目前網址>/tts/v1                  # 伺服器重啟後網址會變
#
#   ./tool/generate_voice_gpu.sh --list                       # 列出可用主播
#   VOICE=新聞女聲01 ./tool/generate_voice_gpu.sh --force       # 指定主播、全部重錄
#   SPEED=0.9 ./tool/generate_voice_gpu.sh                    # 語速 0.5～2.0
set -euo pipefail
cd "$(dirname "$0")/.."

: "${TTS_API_KEY:?請先設定 TTS_API_KEY}"
TTS_BASE="${TTS_BASE:-https://hostels-gerald-return-macintosh.trycloudflare.com/tts/v1}"
TTS_BASE="${TTS_BASE%/}"
VOICE="${VOICE:-}"
SPEED="${SPEED:-0.9}"
ARG="${1:-}"
AUTH=(-H "Authorization: Bearer $TTS_API_KEY")

if [ "$ARG" = "--list" ]; then
  curl -sf "${AUTH[@]}" "$TTS_BASE/voices" | python3 -m json.tool --no-ensure-ascii
  exit 0
fi

command -v ffmpeg >/dev/null || { echo "需要 ffmpeg：brew install ffmpeg" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

tail -n +2 assets/voice/lines.tsv | while IFS=$'\t' read -r id text; do
  [ -z "$id" ] && continue
  out="assets/voice/$id.mp3"
  if [ -f "$out" ] && [ "$ARG" != "--force" ]; then echo "跳過 $id（已存在）"; continue; fi
  echo "產生 $id：$text"
  body="$(TEXT="$text" VOICE="$VOICE" SPEED="$SPEED" python3 -c '
import json, os
d = {"input": os.environ["TEXT"], "speed": float(os.environ["SPEED"])}
if os.environ["VOICE"]:
    d["voice"] = os.environ["VOICE"]
print(json.dumps(d, ensure_ascii=False))')"
  curl -sf -X POST "$TTS_BASE/audio/speech" "${AUTH[@]}" \
    -H "Content-Type: application/json" -d "$body" -o "$tmp/$id.wav"
  ffmpeg -y -loglevel error -i "$tmp/$id.wav" -codec:a libmp3lame -q:a 4 "$out"
done
echo "完成"
