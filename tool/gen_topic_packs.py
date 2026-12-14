#!/usr/bin/env python3
"""用 CLIProxy 產生「英文小對話」主題包（給家長審核後再放進 app）。

用法：
  python3 tool/gen_topic_packs.py 圖書館 動物園 超市
需要環境變數 CLIPROXY_KEY（不要寫進檔案）。輸出到 content/topics/<主題>.json。
只送出主題文字，不含任何孩子的資料。
"""
import concurrent.futures as cf
import json
import os
import re
import sys
import urllib.request

BASE = os.environ.get("CLIPROXY_BASE", "https://cliproxy.zeroegg.tw")
MODEL = os.environ.get("CLIPROXY_MODEL", "")  # 空白 = 伺服器預設
OUT = os.path.join(os.path.dirname(__file__), "..", "content", "topics")

SYSTEM = """你是台灣國小低年級（6～9 歲）英文老師，幫孩子做「生活情境英文小對話」教材。
只輸出一個 JSON 物件，不要任何其他文字。格式：
{
  "topic_zh": "主題中文（繁體）",
  "topic_en": "Topic in English",
  "emoji": "一個代表主題的 emoji",
  "words": [ {"en": "英文單字", "zh": "中文意思", "example": "含這個單字的短句", "example_zh": "例句中文"} ],
  "roles": [ {"id": "kid", "en": "Kid", "zh": "小朋友"}, {"id": "other", "en": "對方的英文稱呼", "zh": "對方中文稱呼"} ],
  "dialogue": [ {"role": "kid 或 other", "en": "英文句子", "zh": "中文翻譯"} ]
}
規則：
- words 剛好 5 個，都是這個情境最常用、具體、孩子看得懂的詞（名詞或動詞為主）。
- dialogue 6 句，kid 和 other 輪流說，由 other 先開口；每句英文最多 8 個字，用最簡單的現在式。
- 對話中至少用到 3 個 words 裡的單字。
- 內容溫和、正向、安全；不出現品牌、真實人名、暴力、恐怖、金錢交易以外的成人話題。
- 不要讓孩子說出或被問到自己的真實姓名、地址、學校、電話等個人資料。
- 中文用台灣繁體中文與台灣用語（例如「捷運」「便利商店」「冰淇淋」）。
- 如果主題不適合兒童，輸出 {"error": "unsuitable"}。"""


def ask(topic: str) -> dict:
    body = {
        "messages": [
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": f"主題：{topic}"},
        ]
    }
    if MODEL:
        body["model"] = MODEL
    req = urllib.request.Request(
        f"{BASE}/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "User-Agent": "kids-ai-learn-content-tool/1.0",
            "Authorization": f"Bearer {os.environ['CLIPROXY_KEY']}",
        },
    )
    with urllib.request.urlopen(req, timeout=180) as r:
        res = json.load(r)
    text = res["choices"][0]["message"]["content"].strip()
    text = re.sub(r"^```(?:json)?\s*|\s*```$", "", text)
    pack = json.loads(text)
    pack["_model"] = res.get("model")
    return pack


def check(pack: dict) -> list[str]:
    """回傳問題清單；空的代表格式和規則都符合。"""
    if "error" in pack:
        return [f"模型判斷不適合：{pack['error']}"]
    p = []
    words = pack.get("words", [])
    lines = pack.get("dialogue", [])
    if len(words) != 5:
        p.append(f"單字數 {len(words)}（應為 5）")
    if len(lines) != 6:
        p.append(f"對話句數 {len(lines)}（應為 6）")
    roles = {r["id"] for r in pack.get("roles", [])}
    if roles != {"kid", "other"}:
        p.append(f"角色 {roles}")
    for i, l in enumerate(lines):
        n = len(re.findall(r"[A-Za-z']+", l.get("en", "")))
        if n > 8:
            p.append(f"第 {i+1} 句 {n} 個字：{l['en']}")
        if l.get("role") not in ("kid", "other"):
            p.append(f"第 {i+1} 句角色 {l.get('role')}")
    if lines and lines[0].get("role") != "other":
        p.append("第一句不是對方先開口")
    used = sum(
        1 for w in words
        if any(w["en"].lower() in l["en"].lower() for l in lines)
    )
    if used < 3:
        p.append(f"對話只用到 {used} 個單字")
    return p


def run(topic: str) -> str:
    try:
        pack = ask(topic)
    except Exception as e:  # noqa: BLE001
        return f"✗ {topic}：{e}"
    problems = check(pack)
    pack["_problems"] = problems
    with open(os.path.join(OUT, f"{topic}.json"), "w", encoding="utf-8") as f:
        json.dump(pack, f, ensure_ascii=False, indent=2)
    return f"{'✓' if not problems else '⚠'} {topic} {problems or ''}"


if __name__ == "__main__":
    if "CLIPROXY_KEY" not in os.environ:
        sys.exit("請先在終端機設定 CLIPROXY_KEY")
    os.makedirs(OUT, exist_ok=True)
    with cf.ThreadPoolExecutor(5) as ex:
        for line in ex.map(run, sys.argv[1:]):
            print(line)
