#!/usr/bin/env python3
"""事先產生「英文小對話」主題包（給家長審核、或預熱伺服器快取）。

用法：
  python3 tool/gen_topic_packs.py 圖書館 動物園 超市
需要環境變數 CLIPROXY_KEY（不要寫進檔案）。輸出到 content/topics/<主題>.json。
"""
import concurrent.futures as cf
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "server"))
from topic_pack import ask, check  # noqa: E402

OUT = os.path.join(os.path.dirname(__file__), "..", "content", "topics")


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
