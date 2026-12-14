#!/usr/bin/env bash
# 把自己寫譜的 SoundFont 版（tool/compose_focus.py）交給 GPU 主機的 ACE-Step 1.5 做 cover：
# 旋律、和弦、段落保留，音色換成較真實的樂器（作法同 autoVideo〈載妳回家〉的 ACE cover）。
#   tool/cover_focus.sh 0.75     # 強度 0～1：越大越貼原譜，越小 AI 越自由
set -euo pipefail
cd "$(dirname "$0")/.."
S=${1:-0.75}
BOX=william@192.168.168.66
ssh $BOX 'mkdir -p ~/focus'
scp -q tool/compose_focus.py $BOX:~/focus/
ssh $BOX "cd ~/focus && ~/DiffSinger/.venv/bin/python compose_focus.py raw.wav && cat > jobs.json <<J
[{\"task_type\":\"cover\",\"src_audio\":\"/home/william/focus/raw.wav\",\"caption\":\"calm instrumental study music, soft felt piano, warm string pad, gentle flute, upright bass, no drums, no vocals, peaceful, low dynamics\",\"lyrics\":\"[Instrumental]\",\"instrumental\":true,\"bpm\":66,\"keyscale\":\"F Major\",\"timesignature\":\"4\",\"duration\":240,\"audio_cover_strength\":$S,\"seed\":11,\"out\":\"/home/william/focus/cover.wav\"}]
J
rm -f cover.wav && flock ~/gpu.lock ~/ACE-Step-1.5/.venv/bin/python ~/ace_hybrid/ace_gen.py jobs.json > cover.log 2>&1"
mkdir -p dist/focus_music
scp -q $BOX:~/focus/cover.wav /tmp/cover_focus.wav
ffmpeg -y -loglevel error -i /tmp/cover_focus.wav -af "afade=t=in:d=3,loudnorm=I=-20:TP=-2" -codec:a libmp3lame -q:a 3 "dist/focus_music/cover_${S}.mp3"
rm -f /tmp/cover_focus.wav
echo "完成 dist/focus_music/cover_${S}.mp3"
