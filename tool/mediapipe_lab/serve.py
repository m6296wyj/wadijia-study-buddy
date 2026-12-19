"""MediaPipe 試驗頁的小伺服器：提供 index.html，並接收手機傳回的 CSV（只有數字）。

用法：python3 tool/mediapipe_lab/serve.py [port] [存檔資料夾]
"""
import http.server
import os
import re
import sys
import time
import urllib.parse

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8799
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(__file__), 'uploads')
ROOT = os.path.dirname(os.path.abspath(__file__))
MAX = 5 * 1024 * 1024


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=ROOT, **kw)

    def do_GET(self):
        # 只提供試驗頁本身，不列目錄、不給其他檔案。
        if self.path.split('?')[0] not in ('/', '/index.html'):
            self.send_error(404)
            return
        super().do_GET()

    def do_POST(self):
        if self.path == '/log':
            n = min(int(self.headers.get('Content-Length') or 0), 4000)
            msg = self.rfile.read(n).decode('utf-8', 'replace').replace('\n', ' ')
            os.makedirs(OUT, exist_ok=True)
            with open(os.path.join(OUT, 'client.log'), 'a') as f:
                f.write(msg + '\n')
            self.send_response(204)
            self.end_headers()
            return
        path, _, query = self.path.partition('?')
        q = urllib.parse.parse_qs(query)
        session = re.sub(r'\D', '', (q.get('s') or [''])[0])[:14] or time.strftime('%Y%m%d%H%M%S')
        n = int(self.headers.get('Content-Length') or 0)
        if n <= 0 or n > MAX:
            self.send_error(413)
            return
        body = self.rfile.read(n)
        folder = os.path.join(OUT, session)
        os.makedirs(folder, exist_ok=True)
        if path == '/frame':
            # 縮圖：只在家長勾選時才會送來，存在暫存資料夾，分析完刪除。
            if not body.startswith(b'\xff\xd8') or n > 200_000:
                self.send_error(400)
                return
            ms = re.sub(r'\D', '', (q.get('ms') or ['0'])[0])[:16]
            verdict = re.sub(r'[^\w ]', '', (q.get('v') or [''])[0])[:20].replace(' ', '_')
            with open(os.path.join(folder, f'{ms}_{verdict}.jpg'), 'wb') as f:
                f.write(body)
        elif path == '/upload':
            text = body.decode('utf-8', 'replace')
            if not text.startswith('ms,face,'):
                self.send_error(400)
                return
            csv = os.path.join(folder, 'frames.csv')
            lines = text.split('\n')
            with open(csv, 'a') as f:
                f.write('\n'.join(lines if not os.path.exists(csv) or os.path.getsize(csv) == 0 else lines[1:]) + '\n')
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.end_headers()
        self.wfile.write('已傳回電腦'.encode())

    def log_message(self, fmt, *args):
        sys.stderr.write('%s %s\n' % (time.strftime('%H:%M:%S'), fmt % args))


http.server.ThreadingHTTPServer(('127.0.0.1', PORT), Handler).serve_forever()
