#!/usr/bin/env python3
"""app.py: ứng dụng backend giả lập chạy ở cổng 8080 trên web1/web2 (Phần 2 của lab).

Cố ý mô phỏng vài đặc điểm của backend thật để tái hiện sự cố production:
  - KEEPALIVE giây: đóng kết nối keep-alive idle sau chừng ấy giây
    (mặc định 5, đúng bằng server.keepAliveTimeout mặc định của Node.js)
  - WORKERS: số request được xử lý CÙNG LÚC (giống số worker / thread pool / DB connection).
    Request vượt quá phải xếp hàng chờ.
  - /tmp/app-mode: ok | error | slow | shed  (đổi bằng lệnh app-mode)
    shed = load shedding: hàng đợi đã dài quá thì trả 503 NGAY thay vì bắt người gọi chờ

Endpoint:
  GET  /api/            chào, kèm tên máy
  GET  /api/slow?ms=N   chiếm 1 worker trong N ms (mặc định 300), rồi trả lời
  GET  /api/stats       bộ đếm: nhận, xong, bỏ dở (client đã bỏ đi), đang chạy; ?reset=1 để đếm lại
  POST /api/order       tạo đơn (không idempotent)
"""
import json, os, socket, socketserver, threading, time
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlparse, parse_qs

NAME = socket.gethostname()
KEEPALIVE = float(os.environ.get("KEEPALIVE", "5"))
WORKERS = int(os.environ.get("WORKERS", "4"))
slots = threading.BoundedSemaphore(WORKERS)
lock = threading.Lock()
stats = {"nhan": 0, "xong": 0, "bo_do": 0, "dang_chay": 0, "loi_500": 0, "tu_choi_503": 0}
waiting = [0]   # số request đang xếp hàng chờ worker


def bump(key, n=1):
    with lock:
        stats[key] += n


def mode():
    try:
        return open("/tmp/app-mode").read().strip() or "ok"
    except OSError:
        return "ok"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"   # giữ kết nối (keep-alive) như server thật
    timeout = KEEPALIVE             # idle quá KEEPALIVE giây thì đóng kết nối

    def reply(self, code, body):
        data = body.encode()
        try:
            self.send_response(code)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("X-App", NAME)
            self.end_headers()
            self.wfile.write(data)
            return True
        except (BrokenPipeError, ConnectionResetError):
            return False            # người gọi đã bỏ đi trước khi có kết quả

    def peer_gone(self):
        """Người gọi đã đóng kết nối chưa? (đọc thử không lấy dữ liệu)"""
        s = self.connection
        try:
            s.setblocking(False)
            return s.recv(1, socket.MSG_PEEK) == b""
        except BlockingIOError:
            return False
        except OSError:
            return True
        finally:
            s.settimeout(KEEPALIVE)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/api/stats":
            with lock:
                snap = dict(stats)
                if "reset" in parse_qs(url.query):
                    for k in stats:
                        stats[k] = 0
            return self.reply(200, json.dumps(snap, ensure_ascii=False) + "\n")
        bump("nhan")
        m = mode()
        if m == "error" and url.path.startswith("/api/"):
            bump("loi_500")
            return self.reply(500, f"{NAME}: lỗi 500 (app-mode error)\n")
        extra = 3.0 if m == "slow" else 0.0
        if url.path == "/api/slow":
            ms = int(parse_qs(url.query).get("ms", ["300"])[0])
            t0 = time.time()
            if m == "shed" and waiting[0] >= WORKERS:   # hàng đợi đã đủ dài: từ chối ngay
                bump("tu_choi_503")
                return self.reply(503, f"{NAME}: quá tải, thử lại sau\n")
            with lock:
                waiting[0] += 1
            slots.acquire()                  # chờ tới lượt có worker rảnh
            with lock:
                waiting[0] -= 1
            try:
                bump("dang_chay")
                time.sleep(ms / 1000 + extra)
                bump("dang_chay", -1)
            finally:
                slots.release()
            waited = time.time() - t0
            if self.peer_gone():             # làm xong rồi mới biết người gọi đã bỏ đi: công cốc
                bump("bo_do")
                self.close_connection = True
                return
            ok = self.reply(200, f"{NAME}: xong sau {waited*1000:.0f} ms (gồm cả xếp hàng)\n")
        else:
            time.sleep(extra)
            ok = self.reply(200, f"Xin chào từ app trên {NAME} (keep-alive {KEEPALIVE:g}s, {WORKERS} worker)\n")
        bump("xong" if ok else "bo_do")

    def do_POST(self):
        bump("nhan")
        n = int(self.headers.get("Content-Length") or 0)
        self.rfile.read(n)
        ok = self.reply(201, f"{NAME}: đã tạo đơn\n")
        bump("xong" if ok else "bo_do")

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} {fmt % args}", flush=True)


class Server(socketserver.ThreadingMixIn, HTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 256


if __name__ == "__main__":
    print(f"app.py trên {NAME}: cổng 8080, keep-alive {KEEPALIVE:g}s, {WORKERS} worker", flush=True)
    Server(("0.0.0.0", 8080), Handler).serve_forever()
