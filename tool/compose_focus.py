#!/usr/bin/env python3
"""自己寫譜、自己編曲的陪讀純音樂（不用 AI 生成）：簡譜級數 + 和弦 → SoundFont 樂器。

作法同 autoVideo/singing/pop_song.py（〈佇遮〉那套）：MIDI 事件 → tinysoundfont + GeneralUser.sf2。
為了陪讀：沒有鼓、沒有歌詞、速度 66、音量起伏小、旋律一級一級走、段落重複（A A' B 間奏 A B A' 尾聲）。

在 GPU 主機跑（那裡有 tinysoundfont 與音色庫）：
  scp tool/compose_focus.py william@192.168.168.66:~/focus/
  ssh william@192.168.168.66 '~/DiffSinger/.venv/bin/python ~/focus/compose_focus.py ~/focus/out.wav'

譜的寫法：「級數:拍數」，0 是休止，' 高八度，, 低八度，例如 "3:2 5:2 | 6:3 5:1"。
"""
import os
import random
import sys

import numpy as np
import soundfile as sf
import tinysoundfont

TITLE = "小河慢慢流"
DO = 65          # F4 = 1（F 大調）
BPM = 66
BEAT = 60 / BPM
BAR = 4 * BEAT
SR = 44100
SF2 = os.path.expanduser("~/soundfonts/GeneralUser.sf2")
random.seed(7)

DEG = {1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 11}
CH = {"I": [0, 4, 7], "ii": [2, 5, 9], "iii": [4, 7, 11], "IV": [5, 9, 12], "V": [7, 11, 14], "vi": [9, 12, 16]}

# ── 譜 ──
MEL = {
    "A": "3:2 5:2 | 6:3 5:1 | 4:2 3:1 2:1 | 2:4 | 3:2 5:2 | 6:2 1':2 | 6:2 4:1 2:1 | 5:4",
    "A2": "3:2 5:2 | 6:3 5:1 | 4:2 3:1 2:1 | 2:4 | 4:2 6:2 | 5:2 2:2 | 3:4 | 1:4",
    "B": "1':2 6:2 | 5:3 3:1 | 2:2 5:2 | 3:4 | 6:2 1':2 | 5:2 3:2 | 2:3 4:1 | 5:4",
}
CHORDS = {
    "A": "I vi IV V I vi ii V",
    "A2": "I vi IV V IV V I I",
    "B": "IV I V vi IV I ii V",
    "intro": "I IV I IV",
    "pause": "vi IV I V vi IV ii V",
    "outro": "IV I IV I",
}
# (段落, 主奏樂器 GM 編號或 None, 主奏力度)
FORM = [
    ("intro", None, 0),
    ("A", 0, 62),        # 鋼琴
    ("A2", 0, 60),
    ("B", 73, 52),       # 長笛，輕
    ("pause", None, 0),  # 只剩分解和弦，讓耳朵休息
    ("A", 11, 55),       # 鐵琴（柔）
    ("B", 0, 58),
    ("A2", 0, 56),
    ("outro", None, 0),
]


def parse(melody):
    notes = []  # (拍位置, 音高或 None, 拍數)
    pos = 0.0
    for tok in melody.replace("|", " ").split():
        d, beats = tok.split(":")
        beats = float(beats)
        if d.startswith("0"):
            notes.append((pos, None, beats))
        else:
            oct_ = 12 * d.count("'") - 12 * d.count(",")
            notes.append((pos, DO + DEG[int(d.strip("',"))] + oct_, beats))
        pos += beats
    return notes


ev = []  # (秒, 開/關, 聲道, 音高, 力度)


def note(ch, key, t0, dur, vel):
    # 一點點人味：起音前後差 15 毫秒內、力度差 ±5
    t0 += random.uniform(-0.015, 0.015)
    vel = max(1, min(127, int(vel + random.uniform(-5, 5))))
    ev.append((max(0.0, t0), 1, ch, key, vel))
    ev.append((t0 + dur, 0, ch, key, 0))


t = 0.0
leads = {}
for sec, inst, lv in FORM:
    chords = CHORDS[sec].split()
    for i, c in enumerate(chords):
        t0 = t + i * BAR
        root = DO - 24 + CH[c][0] % 12             # 貝斯在 F2 附近
        tones = [DO - 12 + iv for iv in CH[c]]     # 和弦在 F3 附近
        last = sec == "outro" and i == len(chords) - 1
        # 貝斯：每小節一個長音（尾聲最後一個拉長）
        note(1, root, t0, (BAR * 2 if last else BAR * 0.95), 50)
        # 弦樂墊底：整小節，很輕
        for m in tones:
            note(2, m, t0, BAR * (2 if last else 1.02), 34)
        # 鋼琴左手：四分音符分解和弦（根-五-八-十），尾聲改一個長和弦
        if last:
            for m in [root + 12] + tones:
                note(0, m, t0, BAR * 2, 48)
        else:
            arp = [root + 12, tones[1], tones[2], tones[1] + 12 if tones[1] + 12 < DO + 5 else tones[0] + 12]
            for k, m in enumerate(arp):
                note(0, m, t0 + k * BEAT, BEAT * 1.6, 46 if k else 52)
    if inst is not None:
        ch = 3 if inst == 0 else {73: 4, 11: 5}[inst]
        for pos, key, beats in parse(MEL[sec]):
            if key is not None:
                note(ch, key, t + pos * BEAT, beats * BEAT * 0.97, lv)
    t += len(chords) * BAR

TOTAL = t + 2 * BAR
ev.sort(key=lambda e: (e[0], e[1]))
syn = tinysoundfont.Synth(samplerate=SR, gain=-3)
sfid = syn.sfload(SF2)
for ch, prog, pan in [(0, 0, 50), (1, 32, 64), (2, 49, 80), (3, 0, 60), (4, 73, 70), (5, 11, 56)]:
    syn.program_select(ch, sfid, 0, prog)        # 鋼琴、木貝斯、慢弦樂、主奏鋼琴、長笛、鐵琴
    syn.control_change(ch, 10, pan)
    syn.control_change(ch, 91, 70)               # 殘響送出
buf, now = [], 0
for t0, on, ch, key, vel in ev + [(TOTAL, 0, 0, 0, 0)]:
    n = int(t0 * SR) - now
    if n > 0:
        buf.append(np.frombuffer(syn.generate(n), dtype=np.float32).copy())
        now += n
    syn.noteon(ch, key, vel) if on else syn.noteoff(ch, key)
mix = np.concatenate(buf).reshape(-1, 2)
sf.write(sys.argv[1], mix / (np.abs(mix).max() + 1e-9) * 0.8, SR)
print(f"{TITLE}：{TOTAL:.0f} 秒")
