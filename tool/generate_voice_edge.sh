#!/usr/bin/env bash
# 用 Edge TTS（免金鑰）產生讀書小幫手的語音，存到 assets/voice/<id>.mp3。
# 只有產生時需要網路；app 播放時完全離線。
# 已存在的檔案會跳過；要重錄請先刪除該 mp3，或加 --force。
#
#   ./tool/generate_voice_edge.sh            # 曉臻（溫暖大姊姊）
#   VOICE=zh-TW-HsiaoYuNeural ./tool/generate_voice_edge.sh --force   # 曉雨（年輕童趣）
set -euo pipefail
cd "$(dirname "$0")/.."

VOICE="${VOICE:-zh-TW-HsiaoChenNeural}"
RATE="${RATE:--10%}"
PITCH="${PITCH:-+3Hz}"
FORCE="${1:-}"

if command -v edge-tts >/dev/null; then
  TTS=edge-tts
elif [ -x "$HOME/Documents/GitHub/edge-tts/venv/bin/edge-tts" ]; then
  TTS="$HOME/Documents/GitHub/edge-tts/venv/bin/edge-tts"
else
  echo "找不到 edge-tts，請先執行：pip install edge-tts" >&2
  exit 1
fi

tail -n +2 assets/voice/lines.tsv | while IFS=$'\t' read -r id text; do
  [ -z "$id" ] && continue
  out="assets/voice/$id.mp3"
  if [ -f "$out" ] && [ "$FORCE" != "--force" ]; then echo "跳過 $id（已存在）"; continue; fi
  echo "產生 $id：$text"
  "$TTS" --voice "$VOICE" --rate="$RATE" --pitch="$PITCH" --text "$text" --write-media "$out"
done
echo "完成"
