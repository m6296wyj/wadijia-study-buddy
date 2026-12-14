#!/usr/bin/env python3
"""小小AI學堂的後端：app 只連這裡，這裡再去問 CLIProxy。

- CLIProxy 金鑰只在這台伺服器（環境變數 CLIPROXY_KEY），不會進 app。
- app 用 KIDS_APP_TOKEN 呼叫；這個憑證只能產生兒童主題包，不能當一般 AI 用。
- 只收主題文字，不收也不記錄任何孩子的資料；紀錄只有時間和主題。
- 只用 Python 標準函式庫，搬到任何機器都能直接跑：

  export CLIPROXY_KEY=...  KIDS_APP_TOKEN=...
  python3 server/kids_api.py --port 8787
或把設定寫在同資料夾的 .env（不進版控），見 .env.example。

API：
  POST /v1/kids/topic-pack   {"text": "我想學圖書館"}
                             或 {"audio": "<base64 WAV>", "format": "wav"}（錄音只在記憶體處理，不存檔）
    200 主題包 JSON
    400 {"error": "too_long" | "empty" | "unsuitable" | "no_speech"}
    502 {"error": "voice_unavailable"}（語音理解暫時失敗）
  用說的時候，回傳的主題包會多一個 "heard"（小幫手聽到的話）。
    401 {"error": "unauthorized"}
    429 {"error": "daily_limit"}
    502 {"error": "busy"}
  GET  /healthz
"""
import argparse
import base64
import hashlib
import json
import os
import re
import sys
import threading
import time
from datetime import date
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))


def _load_env_file() -> None:
    """讀同資料夾的 .env（KEY=VALUE，不進版控）；已有的環境變數優先。"""
    path = os.environ.get("KIDS_ENV_FILE", os.path.join(HERE, ".env"))
    if not os.path.exists(path):
        return
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


_load_env_file()
sys.path.insert(0, HERE)
from topic_pack import ask, check, transcribe  # noqa: E402

TOKEN = os.environ.get("KIDS_APP_TOKEN", "")
MAX_TEXT = 30
MAX_BODY = 700_000  # 約 10 秒 16kHz 錄音的 base64
DAILY_NEW = int(os.environ.get("KIDS_DAILY_NEW", "300"))  # 全站每天最多新產生幾包
CACHE_DIR = os.environ.get("KIDS_CACHE_DIR", os.path.join(HERE, "cache"))
# 事先審核過的主題包：同資料夾的 seed/，或專案裡的 content/topics/。
SEED_DIR = os.environ.get("KIDS_SEED_DIR") or next(
    (d for d in (os.path.join(HERE, "seed"), os.path.join(HERE, "..", "content", "topics"))
     if os.path.isdir(d)),
    "",
)

# 明顯不適合兒童的詞，先擋掉，不送出去（模型也會再判斷一次）。
BLOCK = re.compile(
    r"殺|死|血|槍|刀|炸|毒|酒|菸|煙|賭|性|色情|裸|鬼|自殺|打架|暴力|武器|戰爭"
)

_lock = threading.Lock()
_mem: dict[str, dict] = {}  # 快取：正規化後的文字或主題 → 主題包
_inflight: dict[str, threading.Event] = {}
_today = [date.today(), 0]


def norm(text: str) -> str:
    """去掉「我想學」之類的口頭語和標點，讓同一主題對到同一份快取。"""
    t = re.sub(r"[\s，。！？、,.!?~～「」\"'：:]", "", text)
    t = re.sub(r"^(我|我們)?(想|想要|要)?(學|學習|知道|練習|玩)?(關於)?", "", t)
    t = re.sub(r"^(去|到|在)", "", t)
    t = re.sub(r"(的英文|英文|的東西|的)$", "", t)
    return t or text.strip()


def _key_path(key: str) -> str:
    h = hashlib.sha1(key.encode()).hexdigest()[:16]
    return os.path.join(CACHE_DIR, f"{h}.json")


def cache_get(key: str):
    if key in _mem:
        return _mem[key]
    p = _key_path(key)
    if os.path.exists(p):
        with open(p, encoding="utf-8") as f:
            _mem[key] = json.load(f)
        return _mem[key]
    return None


def cache_put(key: str, pack: dict) -> None:
    _mem[key] = pack
    os.makedirs(CACHE_DIR, exist_ok=True)
    with open(_key_path(key), "w", encoding="utf-8") as f:
        json.dump(pack, f, ensure_ascii=False)


def seed() -> None:
    """把事先做好、審核過的主題包放進快取。"""
    if not SEED_DIR or not os.path.isdir(SEED_DIR):
        return
    for name in os.listdir(SEED_DIR):
        if name.endswith(".json"):
            with open(os.path.join(SEED_DIR, name), encoding="utf-8") as f:
                pack = json.load(f)
            if not pack.get("_problems"):
                pack = {k: v for k, v in pack.items() if not k.startswith("_")}
                cache_put(norm(name[:-5]), pack)
                cache_put(norm(pack["topic_zh"]), pack)


def generate(text: str) -> tuple[int, dict]:
    key = norm(text)
    hit = cache_get(key)
    if hit:
        return 200, hit

    # 同一主題同時有人要，就等第一個產生完，不重複花費。
    with _lock:
        ev = _inflight.get(key)
        mine = ev is None
        if mine:
            if _today[0] != date.today():
                _today[:] = [date.today(), 0]
            if _today[1] >= DAILY_NEW:
                return 429, {"error": "daily_limit"}
            _today[1] += 1
            ev = _inflight[key] = threading.Event()
    if not mine:
        ev.wait(150)
        hit = cache_get(key)
        return (200, hit) if hit else (502, {"error": "busy"})

    try:
        for _ in range(2):  # 不合格就重試一次
            try:
                pack = ask(text)
            except Exception as e:  # noqa: BLE001
                log(f"上游錯誤 {type(e).__name__}: {e}")
                continue
            if pack.get("error"):
                return 400, {"error": "unsuitable"}
            problems = check(pack)
            if not problems:
                cache_put(key, pack)
                cache_put(norm(pack["topic_zh"]), pack)
                return 200, pack
            log(f"格式不合格，重試：{problems}")
        return 502, {"error": "busy"}
    finally:
        with _lock:
            _inflight.pop(key, None)
        ev.set()


def log(msg: str) -> None:
    print(time.strftime("%Y-%m-%d %H:%M:%S"), msg, flush=True)


class Handler(BaseHTTPRequestHandler):
    server_version = "kids-api/1.0"

    def log_message(self, *args):  # 不記錄 IP 等連線資訊
        pass

    def _send(self, code: int, obj: dict) -> None:
        data = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/healthz":
            return self._send(200, {"ok": True})
        self._send(404, {"error": "not_found"})

    def do_POST(self):
        if self.path != "/v1/kids/topic-pack":
            return self._send(404, {"error": "not_found"})
        if not TOKEN or self.headers.get("Authorization") != f"Bearer {TOKEN}":
            return self._send(401, {"error": "unauthorized"})
        try:
            n = int(self.headers.get("Content-Length", 0))
            if n > MAX_BODY:
                return self._send(400, {"error": "too_long"})
            req = json.loads(self.rfile.read(n) or b"{}")
            text = str(req.get("text", "")).strip()
            audio = req.get("audio")
        except (ValueError, AttributeError):
            return self._send(400, {"error": "bad_request"})
        heard = None
        if audio:
            try:
                wav = base64.b64decode(str(audio), validate=True)
            except ValueError:
                return self._send(400, {"error": "bad_request"})
            if wav[:4] != b"RIFF" or wav[8:12] != b"WAVE":
                return self._send(400, {"error": "bad_request"})
            t0 = time.time()
            try:
                heard = transcribe(wav)
            except Exception as e:  # noqa: BLE001
                log(f"語音理解失敗 {type(e).__name__}: {e}")
                return self._send(502, {"error": "voice_unavailable"})
            finally:
                del wav, audio  # 錄音不留
            log(f"聽到 {len(heard)} 字 {time.time()-t0:.1f}s")
            if not heard:
                return self._send(400, {"error": "no_speech", "heard": ""})
            text = heard
        if not text:
            return self._send(400, {"error": "empty"})
        if len(text) > MAX_TEXT and heard is None:
            return self._send(400, {"error": "too_long"})
        text = text[:60]
        if BLOCK.search(text):
            log("擋下不適合的主題")
            return self._send(400, {"error": "unsuitable", "heard": heard})
        t0 = time.time()
        code, body = generate(text)
        log(f"{code} 主題={body.get('topic_zh', body.get('error'))} {time.time()-t0:.1f}s")
        if heard is not None:
            body = {**body, "heard": heard}
        self._send(code, body)


if __name__ == "__main__":
    # Windows 主控台預設不是 UTF-8，紀錄有中文。
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8")
        except (AttributeError, ValueError):
            pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8787)
    a = ap.parse_args()
    for k in ("CLIPROXY_KEY", "KIDS_APP_TOKEN"):
        if not os.environ.get(k):
            sys.exit(f"請先設定環境變數 {k}")
    seed()
    log(f"kids-api 啟動 http://{a.host}:{a.port}（快取 {len(_mem)} 筆）")
    ThreadingHTTPServer((a.host, a.port), Handler).serve_forever()
