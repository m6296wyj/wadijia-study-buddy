#!/usr/bin/env python3
"""用 GPU 主機的 Stable Audio Open 產生陪讀自然聲（雨聲、溪流…），接成 5 分鐘無接縫循環。

Stable Audio Open 一段最長 47 秒：去掉頭尾、用 6 秒等功率交叉淡化把尾巴接回開頭，
得到可無限循環的一段，再重複到 5 分鐘（頭尾淡入淡出、音量 -24 LUFS）。
要在 GPU 主機上跑（那裡有 numpy、soundfile、ffmpeg，API 在 localhost:8820）：
  scp tool/gen_nature.py william@192.168.168.66:~/focus/
  ssh william@192.168.168.66 '~/DiffSinger/.venv/bin/python ~/focus/gen_nature.py ~/focus/nature'
"""
import json
import os
import subprocess
import sys
import urllib.request

import numpy as np
import soundfile as sf

API = "http://127.0.0.1:8820/sfx"
NEG = "music, melody, voice, speech, people talking, birds chirping, thunder, sudden loud noise, low quality"
SOUNDS = {
    "小雨_窗外": "gentle steady rain on a window, soft rain ambience, continuous, calm, no thunder",
    "雨打屋簷": "light rain on a roof, soft pattering, continuous, cozy ambience",
    "溪流": "gentle forest stream, softly flowing water over small rocks, continuous, calm ambience",
    "海浪": "soft ocean waves on a sandy beach, slow and calm, distant, continuous",
    "微風樹林": "soft wind through trees, rustling leaves, calm forest ambience",
    "壁爐": "crackling fireplace, soft fire crackle, cozy, continuous",
}
FADE = 6.0      # 循環接縫交叉淡化秒數
TOTAL = 300.0   # 輸出長度

out_dir = sys.argv[1]
os.makedirs(out_dir, exist_ok=True)
for i, (name, prompt) in enumerate(SOUNDS.items()):
    mp3 = os.path.join(out_dir, f"{name}.mp3")
    if os.path.exists(mp3):
        print("跳過", name, flush=True)
        continue
    print("產生", name, flush=True)
    body = json.dumps({"prompt": prompt, "neg": NEG, "duration": 47, "seed": 300 + i}).encode()
    req = urllib.request.Request(API, body, {"Content-Type": "application/json"})
    raw = os.path.join(out_dir, f"{name}_raw.wav")
    with open(raw, "wb") as f:
        f.write(urllib.request.urlopen(req, timeout=900).read())
    x, sr = sf.read(raw, always_2d=True)
    x = x[int(1.0 * sr): len(x) - int(1.5 * sr)]          # 去掉起頭與收尾
    n = int(FADE * sr)
    w = np.linspace(0, np.pi / 2, n)[:, None]
    head = x[:n] * np.sin(w) + x[-n:] * np.cos(w)          # 尾巴淡出、開頭淡入（等功率）
    loop = np.concatenate([head, x[n:-n]])
    reps = int(np.ceil(TOTAL * sr / len(loop)))
    y = np.tile(loop, (reps, 1))[: int(TOTAL * sr)]
    wav = os.path.join(out_dir, f"{name}.wav")
    sf.write(wav, y, sr)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-af",
                    f"afade=t=in:d=3,afade=t=out:st={TOTAL - 3}:d=3,loudnorm=I=-24:TP=-3",
                    "-ar", "44100", "-codec:a", "libmp3lame", "-q:a", "4", mp3], check=True)
    os.remove(wav)
    print(f"  完成（循環一段 {len(loop) / sr:.0f} 秒）", flush=True)
