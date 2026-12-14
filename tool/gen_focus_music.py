#!/usr/bin/env python3
"""用家裡 GPU 主機的配樂 API 產生陪讀背景音樂（純音樂、平靜、無歌詞）。

依研究：寫作業時的背景音要無歌詞、速度中慢、節奏簡單、起伏小（見 README）。
需要與 GPU 主機在同一個區網。輸出到 dist/focus_music/（不進 git）。

  python3 tool/gen_focus_music.py            # 產生全部（已存在的跳過）
  python3 tool/gen_focus_music.py 03 07      # 只產生指定編號
"""
import json
import pathlib
import subprocess
import sys
import time
import urllib.request

API = "http://192.168.168.66:8820/music"
SECONDS = 240  # API 上限
COMMON = "instrumental, no vocals, calm, steady, simple, repetitive, low dynamics, soft, gentle, background music for studying"

TRACKS = {
    "01_鋼琴lofi": "lo-fi study music, soft felt piano, warm pads, gentle brushed drums, vinyl crackle, 70 bpm",
    "02_環境鋼琴": "ambient, soft piano, warm pads, no drums, slow, minimal, 60 bpm",
    "03_吉他lofi": "lo-fi chillhop, mellow nylon acoustic guitar, soft kick, light hi-hat, 72 bpm",
    "04_音樂盒": "gentle music box and celesta, soft strings pad, lullaby-like, no drums, 64 bpm",
    "05_木琴": "soft marimba and kalimba, warm pads, light shaker, peaceful, 68 bpm",
    "06_弦樂": "soft string quartet, slow sustained chords, cinematic calm, no drums, 60 bpm",
    "07_電鋼琴": "lo-fi jazz, mellow electric rhodes piano, upright bass, soft brushed drums, 70 bpm",
    "08_雨聲鋼琴": "soft piano with gentle rain ambience, warm pads, no drums, 62 bpm",
    "09_長笛": "soft flute and harp, light pads, pastoral, no drums, 66 bpm",
    "10_合成器pad": "ambient electronic, warm analog synth pads, soft arpeggio, no drums, deep and smooth, 60 bpm",
}

out = pathlib.Path(__file__).resolve().parent.parent / "dist" / "focus_music"
out.mkdir(parents=True, exist_ok=True)
pick = sys.argv[1:]
for i, (name, style) in enumerate(TRACKS.items()):
    if pick and name[:2] not in pick:
        continue
    mp3 = out / f"{name}.mp3"
    if mp3.exists():
        print(f"跳過 {name}（已存在）", flush=True)
        continue
    body = json.dumps({"prompt": f"{style}, {COMMON}", "duration": SECONDS, "seed": 100 + i}).encode()
    t = time.time()
    print(f"產生 {name} …", flush=True)
    try:
        req = urllib.request.Request(API, body, {"Content-Type": "application/json"})
        wav = urllib.request.urlopen(req, timeout=1800).read()
    except Exception as e:  # 一首失敗不影響其他首
        print(f"  失敗：{e}", flush=True)
        continue
    tmp = out / f"{name}.wav"
    tmp.write_bytes(wav)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(tmp), "-codec:a", "libmp3lame", "-q:a", "4", str(mp3)], check=True)
    tmp.unlink()
    print(f"  完成 {time.time() - t:.0f} 秒", flush=True)
print("全部完成：", out)
