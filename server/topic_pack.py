"""英文小對話主題包：提示詞、呼叫 CLIProxy、檢查格式。伺服器和工具共用。"""
import base64
import json
import os
import re
import urllib.request

BASE = os.environ.get("CLIPROXY_BASE", "https://cliproxy.zeroegg.tw")
MODEL = os.environ.get("CLIPROXY_MODEL", "")  # 空白 = 伺服器預設
# 聽錄音用的模型：CLIProxy 上目前只有 gpt-6.3-astra 收音訊（2026-12-14 實測）。
AUDIO_MODEL = os.environ.get("CLIPROXY_AUDIO_MODEL", "gpt-6.3-astra")

HEAR = """這是台灣小朋友（6～12 歲）用中文說「想學什麼英文」的錄音。
只輸出聽到的話（台灣繁體中文逐字稿），不要加任何說明、引號或標點以外的文字。
如果沒有人說話、只有雜音、或完全聽不清楚，只輸出：（聽不清楚）"""

SYSTEM = """你是台灣國小低年級（6～9 歲）英文老師，幫孩子做「生活情境英文小對話」教材。
孩子會用中文說出想學的東西（可能是一句話或語音辨識的結果，可能有錯字），先判斷孩子想學的生活情境，再產生教材。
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


def ask(text: str, timeout: float = 120) -> dict:
    """把孩子說的話送給 CLIProxy，回傳主題包（dict）。"""
    body = {
        "messages": [
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": f"孩子說：「{text}」"},
        ]
    }
    if MODEL:
        body["model"] = MODEL
    req = urllib.request.Request(
        f"{BASE}/v1/chat/completions",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "User-Agent": "kids-ai-learn/1.0",
            "Authorization": f"Bearer {os.environ['CLIPROXY_KEY']}",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        res = json.load(r)
    out = res["choices"][0]["message"]["content"].strip()
    out = re.sub(r"^```(?:json)?\s*|\s*```$", "", out)
    return json.loads(out)


def _post(path: str, body: dict, timeout: float) -> dict:
    req = urllib.request.Request(
        f"{BASE}{path}",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "User-Agent": "kids-ai-learn/1.0",
            "Authorization": f"Bearer {os.environ['CLIPROXY_KEY']}",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def transcribe(wav: bytes, timeout: float = 60) -> str:
    """把孩子的錄音（WAV）交給 CLIProxy 聽，回傳逐字稿；聽不清楚回傳空字串。
    錄音只在記憶體裡，不寫檔。直連 CLIProxy 的 /v1/responses（chat 介面會轉錯音訊格式）。"""
    url = "data:audio/wav;base64," + base64.b64encode(wav).decode()
    res = _post(
        "/v1/responses",
        {
            "model": AUDIO_MODEL,
            "input": [
                {
                    "role": "user",
                    "content": [
                        {"type": "input_text", "text": HEAR},
                        {"type": "input_audio", "audio_url": url,
                         "format": {"type": "audio/wav"}},
                    ],
                }
            ],
        },
        timeout,
    )
    text = "".join(
        c.get("text", "")
        for o in res.get("output", [])
        for c in (o.get("content") or [])
        if isinstance(c, dict)
    ).strip()
    if not text or "聽不清楚" in text:
        return ""
    return text.strip("「」\"' ")


def check(pack: dict) -> list[str]:
    """回傳問題清單；空的代表格式和規則都符合。"""
    if "error" in pack:
        return [f"不適合：{pack['error']}"]
    p = []
    words = pack.get("words") or []
    lines = pack.get("dialogue") or []
    for k in ("topic_zh", "topic_en", "emoji"):
        if not isinstance(pack.get(k), str) or not pack[k]:
            p.append(f"缺少 {k}")
    if len(words) != 5:
        p.append(f"單字數 {len(words)}（應為 5）")
    for w in words:
        if not all(isinstance(w.get(k), str) and w[k] for k in ("en", "zh", "example", "example_zh")):
            p.append(f"單字欄位不完整：{w}")
    if len(lines) != 6:
        p.append(f"對話句數 {len(lines)}（應為 6）")
    roles = {r.get("id") for r in pack.get("roles") or []}
    if roles != {"kid", "other"}:
        p.append(f"角色 {roles}")
    for i, l in enumerate(lines):
        n = len(re.findall(r"[A-Za-z']+", l.get("en", "")))
        if n == 0 or n > 8:
            p.append(f"第 {i+1} 句 {n} 個字：{l.get('en')}")
        if l.get("role") not in ("kid", "other"):
            p.append(f"第 {i+1} 句角色 {l.get('role')}")
        if not l.get("zh"):
            p.append(f"第 {i+1} 句沒有中文")
    if lines and lines[0].get("role") != "other":
        p.append("第一句不是對方先開口")
    used = sum(
        1 for w in words
        if any(str(w.get("en", "")).lower() in l.get("en", "").lower() for l in lines)
    )
    if used < 3:
        p.append(f"對話只用到 {used} 個單字")
    return p
