#!/usr/bin/env python3
"""把 design/ocean_q/sprites/_raw/ 的生成原圖整理成可用素材。

1. 清 alpha：生成圖主體 alpha 常是 252（微透），邊緣有零星雜點。
2. 表情對齊：happy/blink 是用 edit 從 normal 改的，身體會有細微重繪差異，
   切換時會「抖」。這裡只取臉部有實際變化的區塊（羽化遮罩）貼回 normal，
   所以三張的身體逐像素相同、只有眼睛嘴巴不同。
3. 依 normal 的外框裁切，三張同尺寸同對齊，長邊縮到 MAX 以內。
4. 輸出：design/ocean_q/sprites/*.png（母檔）、tool/ocean/q25/assets/*.webp（小樣用）。

用法：python3 tool/ocean/q25/build_sprites.py
"""
import json
import os

import cv2
import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
RAW = os.path.join(ROOT, "design/ocean_q/sprites/_raw")
OUT_PNG = os.path.join(ROOT, "design/ocean_q/sprites")
OUT_WEBP = os.path.join(ROOT, "tool/ocean/q25/assets")

# name: 長邊上限（px）。小魚群體型小，不用那麼大
CHARS = {
    "clown": 448, "tang": 448, "purple": 384, "pink": 384, "blue": 256,
    "turtle": 512, "whale": 512, "jelly": 384, "star": 320,
}
PROPS = {"fg_coral": 512, "fg_coral2": 512, "fg_anemone": 448, "fg_seaweed": 448}
BG = {"bg_far2": ("bg_far", 1600), "mid_floor": ("mid_floor", 1600)}


def load(path):
    a = np.array(Image.open(path).convert("RGBA")).astype(np.float32)
    al = a[..., 3]
    al[al < 14] = 0
    al[al >= 236] = 255
    # 去掉離主體很遠的小雜點：只保留面積夠大的連通塊
    m = (al > 0).astype(np.uint8)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(m, 8)
    if n > 1:
        big = stats[1:, cv2.CC_STAT_AREA].max()
        for i in range(1, n):
            if stats[i, cv2.CC_STAT_AREA] < big * 0.004:
                al[lab == i] = 0
    a[..., 3] = al
    return a


def align(base, var):
    """以 alpha 做相位相關估計平移，把 var 對齊 base。"""
    (dx, dy), _ = cv2.phaseCorrelate(base[..., 3] / 255.0, var[..., 3] / 255.0)
    M = np.float32([[1, 0, -dx], [0, 1, -dy]])
    h, w = base.shape[:2]
    return cv2.warpAffine(var, M, (w, h), flags=cv2.INTER_LINEAR, borderValue=0), (dx, dy)


def face_merge(base, var):
    var, shift = align(base, var)
    both = (base[..., 3] > 200) & (var[..., 3] > 200)
    diff = np.abs(base[..., :3] - var[..., :3]).sum(2)
    d = ((diff > 110) & both).astype(np.uint8)
    d = cv2.morphologyEx(d, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))
    # 只留明顯的變化塊（眼、嘴），丟掉零碎重繪雜訊
    n, lab, stats, _ = cv2.connectedComponentsWithStats(d, 8)
    keep = np.zeros_like(d)
    area_min = d.size * 0.0004
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= area_min:
            keep[lab == i] = 1
    r = max(9, int(min(base.shape[:2]) * 0.022))
    keep = cv2.dilate(keep, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1)))
    mask = cv2.GaussianBlur(keep.astype(np.float32), (0, 0), r * 0.45)
    mask = np.clip(mask * 1.4, 0, 1) * both.astype(np.float32)
    mask = cv2.GaussianBlur(mask, (0, 0), 2)
    out = base.copy()
    out[..., :3] = base[..., :3] * (1 - mask[..., None]) + var[..., :3] * mask[..., None]
    return out, float(keep.mean()), shift


def bbox(al, pad):
    ys, xs = np.where(al > 0)
    h, w = al.shape
    return (max(0, xs.min() - pad), max(0, ys.min() - pad),
            min(w, xs.max() + pad + 1), min(h, ys.max() + pad + 1))


def to_img(a):
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")


def save(img, name, webp_q=86):
    img.save(os.path.join(OUT_PNG, name + ".png"), optimize=True)
    img.save(os.path.join(OUT_WEBP, name + ".webp"), "WEBP", quality=webp_q, method=6)


def fit(img, longest):
    s = longest / max(img.size)
    if s < 1:
        img = img.resize((round(img.width * s), round(img.height * s)), Image.LANCZOS)
    return img


def main():
    os.makedirs(OUT_WEBP, exist_ok=True)
    meta = {}
    for name, longest in CHARS.items():
        base = load(os.path.join(RAW, f"{name}_normal.png"))
        frames = {"normal": base}
        for k in ("happy", "blink", "eat"):
            p = os.path.join(RAW, f"{name}_{k}.png")
            if not os.path.exists(p):
                if k != "eat": print("  缺", name, k)
                continue
            v = load(p)
            if v.shape != base.shape:
                v = np.array(Image.fromarray(v.astype(np.uint8)).resize(base.shape[1::-1], Image.LANCZOS)).astype(np.float32)
            frames[k], frac, shift = face_merge(base, v)
            print(f"  {name}_{k}: 遮罩 {frac*100:.1f}%  平移 ({shift[0]:.1f},{shift[1]:.1f})")
        box = bbox(base[..., 3], pad=int(max(base.shape) * 0.012))
        for k, a in frames.items():
            img = fit(to_img(a).crop(box), longest)
            save(img, f"{name}_{k}")
        meta[name] = {"w": img.width, "h": img.height}
        # 轉身中間圖（正面）：輪廓不同，不做臉部合成；裁自己的外框，
        # 高度對齊側面圖（正面看高度≈側面高度），小樣裡再按比例畫
        p = os.path.join(RAW, f"{name}_turn.png")
        if os.path.exists(p):
            t = load(p)
            ti = to_img(t).crop(bbox(t[..., 3], pad=int(max(t.shape) * 0.012)))
            th = img.height * 0.98
            ti = ti.resize((round(ti.width * th / ti.height), round(th)), Image.LANCZOS)
            save(ti, f"{name}_turn")
            meta[name]["turn_w"] = ti.width
            print(f"  {name}_turn: {ti.width}x{ti.height}（側面 {img.width}x{img.height}）")
    for name, longest in PROPS.items():
        a = load(os.path.join(RAW, f"{name}.png"))
        img = fit(to_img(a).crop(bbox(a[..., 3], 4)), longest)
        save(img, name)
        meta[name] = {"w": img.width, "h": img.height}
    for raw, (name, width) in BG.items():
        im = Image.open(os.path.join(RAW, raw + ".png"))
        if name == "bg_far":
            im = im.convert("RGB")
            arr = np.array(im)
            # 遠景圖裡畫死的泡泡會跟動態泡泡打架，修掉
            hsv = cv2.cvtColor(arr, cv2.COLOR_RGB2HSV)
            bub = ((hsv[..., 1] < 60) & (hsv[..., 2] > 200)).astype(np.uint8)
            bub[: int(arr.shape[0] * 0.12)] = 0  # 水面亮紋保留
            bub = cv2.dilate(bub, np.ones((7, 7), np.uint8))
            arr = cv2.inpaint(arr, bub, 9, cv2.INPAINT_TELEA)
            im = Image.fromarray(arr)
            im = fit(im, width)
            im.save(os.path.join(OUT_PNG, name + ".png"), optimize=True)
            im.save(os.path.join(OUT_WEBP, name + ".webp"), "WEBP", quality=82, method=6)
        else:
            a = load(os.path.join(RAW, raw + ".png"))
            img = to_img(a)
            x0, y0, x1, y1 = bbox(a[..., 3], 0)
            img = fit(img.crop((0, y0, img.width, img.height)), width)
            save(img, name)
        meta[name] = {"w": im.width if name == "bg_far" else img.width,
                      "h": im.height if name == "bg_far" else img.height}
    with open(os.path.join(OUT_WEBP, "meta.json"), "w") as f:
        json.dump(meta, f, indent=1)
    tot = sum(os.path.getsize(os.path.join(OUT_WEBP, f)) for f in os.listdir(OUT_WEBP))
    print(f"assets 總大小 {tot/1024:.0f} KB")


if __name__ == "__main__":
    main()
