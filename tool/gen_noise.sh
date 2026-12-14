#!/usr/bin/env bash
# 產生陪讀用的白噪音／粉紅噪音／棕色噪音（各 5 分鐘、頭尾淡入淡出、音量 -24 LUFS），輸出到 dist/noise/。
# 研究：白／粉紅噪音對容易分心的孩子在專注作業上有小幅幫助，對不易分心的孩子反而略有干擾（Nigg 等 2024 統合分析）。
# 白噪音原聲太刺耳，所以濾掉 9 kHz 以上。
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/noise
for spec in "白噪音_柔和|white|lowpass=f=9000,highpass=f=60" "粉紅噪音|pink|highpass=f=40" "棕色噪音|brown|highpass=f=30"; do
  IFS='|' read -r name color filt <<< "$spec"
  ffmpeg -y -loglevel error -f lavfi -i "anoisesrc=color=${color}:sample_rate=44100:amplitude=0.5:duration=300" \
    -af "${filt},afade=t=in:d=3,afade=t=out:st=297:d=3,loudnorm=I=-24:TP=-3" \
    -ac 2 -ar 44100 -codec:a libmp3lame -q:a 4 "dist/noise/${name}.mp3"
  echo "完成 ${name}"
done
