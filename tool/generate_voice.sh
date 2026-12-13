#!/usr/bin/env bash
# 用生活網配音 API 產生讀書小幫手的語音（新主播-50），存到 assets/voice/<id>.mp3。
# 需要先設定環境變數 VOICE_API_KEY。已存在的檔案會跳過；要重錄請先刪除該 mp3。
#
#   ./tool/generate_voice.sh
set -euo pipefail
cd "$(dirname "$0")/.."
V="$HOME/.claude/skills/voice-api/scripts/voice.py"
VOICE="${VOICE:-新主播-50}"
: "${VOICE_API_KEY:?請先設定 VOICE_API_KEY}"

tail -n +2 assets/voice/lines.tsv | while IFS=$'\t' read -r id text; do
  [ -z "$id" ] && continue
  out="assets/voice/$id.mp3"
  if [ -f "$out" ]; then echo "跳過 $id（已存在）"; continue; fi
  echo "產生 $id：$text"
  python3 "$V" mandarin "$text" -o "$out" --voice "$VOICE"
done
echo "完成"
