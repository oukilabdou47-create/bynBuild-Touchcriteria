#!/usr/bin/env python3
"""
جسر الكمبيوتر واللاسلكي (PC & Wireless ADB Bridge) لتطبيق محاكي الماوس.
يعمل بمكتبات Python القياسية فقط دون الحاجة لتثبيت أي حزم إضافية.

أمثلة الاستخدام:
  1) تشغيل الجسر عبر USB:
     adb reverse tcp:8765 tcp:8765
     python pc_bridge/bridge.py

  2) تشغيل الجسر عبر Wi-Fi (Wireless ADB):
     python pc_bridge/bridge.py --serial 192.168.1.20:5555 --host 0.0.0.0 --port 8765

  3) إقران تصحيح الأخطاء اللاسلكي (Android 11+):
     python pc_bridge/bridge.py pair --pair-addr 192.168.1.20:37000 --code 123456 --connect-addr 192.168.1.20:41000
"""

import argparse
import hmac
import json
import re
import secrets
import shutil
import socket
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

MAX_COORD = 10000
MAX_DURATION_MS = 10000
MAX_KEYCODE = 1000
MAX_BODY_BYTES = 16 * 1024


def clamp(value, lo, hi):
    return max(lo, min(hi, int(value)))


def build_safe_text_cmd(raw_text: str) -> str:
    cleaned = raw_text.replace("\x00", "").replace("\r", "").replace("\n", "")
    encoded = cleaned.replace(" ", "%s")
    posix_escaped = encoded.replace("'", "'\"'\"'")
    return f"input text '{posix_escaped}'"


def build_shell_command(action: str, payload: dict):
    def get_int(key: str, default: int) -> int:
        val = payload.get(key, default)
        try:
            return int(val)
        except (TypeError, ValueError):
            return default

    if action == "tap":
        x = clamp(get_int("x", 0), 0, MAX_COORD)
        y = clamp(get_int("y", 0), 0, MAX_COORD)
        return f"input tap {x} {y}"
    if action == "doubleTap":
        x = clamp(get_int("x", 0), 0, MAX_COORD)
        y = clamp(get_int("y", 0), 0, MAX_COORD)
        return f"input tap {x} {y} && sleep 0.08 && input tap {x} {y}"
    if action == "longPress":
        x = clamp(get_int("x", 0), 0, MAX_COORD)
        y = clamp(get_int("y", 0), 0, MAX_COORD)
        dur = clamp(get_int("duration", 600), 1, MAX_DURATION_MS)
        return f"input swipe {x} {y} {x} {y} {dur}"
    if action == "swipe":
        x1 = clamp(get_int("x1", 0), 0, MAX_COORD)
        y1 = clamp(get_int("y1", 0), 0, MAX_COORD)
        x2 = clamp(get_int("x2", 0), 0, MAX_COORD)
        y2 = clamp(get_int("y2", 0), 0, MAX_COORD)
        dur = clamp(get_int("duration", 300), 1, MAX_DURATION_MS)
        return f"input swipe {x1} {y1} {x2} {y2} {dur}"
    if action == "scroll":
        x = clamp(get_int("x", 540), 0, MAX_COORD)
        y = clamp(get_int("y", 1000), 0, MAX_COORD)
        dy = clamp(get_int("dy", -300), -2000, 2000)
        end_y = clamp(y + dy, 0, MAX_COORD)
        dur = clamp(get_int("duration", 180), 1, MAX_DURATION_MS)
        return f"input swipe {x} {y} {x} {end_y} {dur}"
    if action == "keyEvent":
        code = clamp(get_int("keyCode", 4), 0, MAX_KEYCODE)
        return f"input keyevent {code}"
    if action == "keyCombo":
        raw_keys = payload.get("keys")
        if not isinstance(raw_keys, list) or not raw_keys:
            return None
        safe_keys = []
        for item in raw_keys[:6]:
            try:
                safe_keys.append(str(clamp(int(item), 0, MAX_KEYCODE)))
            except (TypeError, ValueError):
                return None
        return "input keycombination " + " ".join(safe_keys)
    if action == "text":
        txt = payload.get("text", "")
        if not isinstance(txt, str) or not txt:
            return None
        return build_safe_text_cmd(txt)
    if action == "notifications":
        return "cmd statusbar expand-notifications"
    if action == "quickSettings":
        return "cmd statusbar expand-settings"
    return None


def find_adb() -> str:
    adb = shutil.which("adb")
    if not adb:
        raise RuntimeError(
            "لم يتم العثور على أداة adb في PATH. ثبّت Android Platform Tools وأضفها إلى PATH."
        )
    return adb


def run_adb(args: list, serial: str = "", timeout: int = 8):
    adb = find_adb()
    cmd = [adb]
    if serial:
        cmd.extend(["-s", serial])
    cmd.extend(args)
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
        shell=False,
    )


def detect_connected_device(preferred_serial: str = ""):
    if preferred_serial:
        return preferred_serial
    res = run_adb(["devices"], timeout=5)
    for line in res.stdout.splitlines()[1:]:
        parts = line.strip().split()
        if len(parts) >= 2 and parts[1] == "device":
            return parts[0]
    return ""


def get_screen_size(serial: str = ""):
    try:
        res = run_adb(["shell", "wm", "size"], serial=serial, timeout=5)
        match = re.search(r"(\d+)x(\d+)", res.stdout)
        if match:
            return int(match.group(1)), int(match.group(2))
    except Exception:
        pass
    return 1080, 2400


def get_lan_ip() -> str:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        sock.connect(("8.8.8.8", 80))
        return sock.getsockname()[0]
    except Exception:
        return "127.0.0.1"
    finally:
        sock.close()


WEB_REMOTE_HTML = """<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>جسر البيسي — محاكي الماوس</title>
  <style>
    :root { color-scheme: dark; --bg:#0e1016; --card:#171b26; --accent:#7c6cff; --txt:#eef0f8; --muted:#97a0b6; }
    * { box-sizing:border-box; }
    body { margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--txt); padding:16px; }
    .wrap { max-width:560px; margin:0 auto; display:flex; flex-direction:column; gap:12px; }
    .card { background:var(--card); border:1px solid #262c3d; border-radius:16px; padding:14px; }
    h1 { margin:0 0 8px; font-size:18px; }
    .row { display:flex; gap:8px; flex-wrap:wrap; align-items:center; }
    input, button { border-radius:10px; border:1px solid #30374b; background:#11141d; color:var(--txt); padding:9px 12px; font-size:14px; }
    input { flex:1; }
    button { cursor:pointer; background:#23283a; font-weight:600; }
    button.primary { background:var(--accent); border-color:var(--accent); }
    #pad { height:280px; border:2px dashed #3b425c; border-radius:16px; display:flex; align-items:center; justify-content:center; color:var(--muted); user-select:none; touch-action:none; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="card">
      <h1>جسر البيسي واللاسلكي (ADB)</h1>
      <div class="row">
        <input id="tok" placeholder="أدخل رمز المصادقة (Token)" />
        <button class="primary" onclick="ping()">فحص</button>
      </div>
      <div id="st" style="margin-top:8px;font-size:13px;color:var(--muted)">جاهز</div>
    </div>
    <div class="card">
      <div id="pad">اضغط للنقر أو اسحب للتمرير على الهاتف</div>
      <div class="row" style="margin-top:10px">
        <button onclick="k(4)">رجوع</button>
        <button onclick="k(3)">الرئيسية</button>
        <button onclick="k(187)">الأخيرة</button>
        <button onclick="k(24)">صوت +</button>
        <button onclick="k(25)">صوت -</button>
        <button onclick="k(26)">طاقة</button>
      </div>
    </div>
    <div class="card">
      <div class="row">
        <input id="txt" placeholder="نص إنجليزي لإرساله..." />
        <button class="primary" onclick="sendTxt()">إرسال</button>
      </div>
    </div>
  </div>
  <script>
    let W=1080, H=2400;
    const tok=document.getElementById('tok'), st=document.getElementById('st'), pad=document.getElementById('pad');
    const hdr=()=>({'Content-Type':'application/json','X-Auth-Token':tok.value.trim()});
    async function ping(){
      try{
        const r=await fetch('/api/ping',{headers:hdr()});
        const j=await r.json();
        if(!r.ok||!j.ok) throw new Error(j.error||r.status);
        W=j.width||1080; H=j.height||2400;
        st.style.color='#22c55e'; st.textContent='متصل: '+(j.device||'adb')+' ('+W+'×'+H+')';
      }catch(e){ st.style.color='#ef4444'; st.textContent='خطأ: '+e.message; }
    }
    async function act(p){
      try{
        const r=await fetch('/api/action',{method:'POST',headers:hdr(),body:JSON.stringify(p)});
        const j=await r.json();
        if(!r.ok||!j.ok) throw new Error(j.error||r.status);
        st.style.color='#22c55e'; st.textContent='تم: '+p.action+' ('+(j.latencyMs||0)+'ms)';
      }catch(e){ st.style.color='#ef4444'; st.textContent='خطأ: '+e.message; }
    }
    const k=c=>act({action:'keyEvent',keyCode:c});
    const sendTxt=()=>{const t=document.getElementById('txt').value; if(t) act({action:'text',text:t});};
    let s=null;
    pad.addEventListener('pointerdown',e=>{const r=pad.getBoundingClientRect(); s={x:(e.clientX-r.left)/r.width,y:(e.clientY-r.top)/r.height,t:Date.now()};});
    pad.addEventListener('pointerup',e=>{
      if(!s) return;
      const r=pad.getBoundingClientRect();
      const x=(e.clientX-r.left)/r.width, y=(e.clientY-r.top)/r.height;
      const d=Math.hypot(x-s.x,y-s.y);
      if(d<0.04) act({action:'tap',x:Math.round(x*W),y:Math.round(y*H)});
      else act({action:'swipe',x1:Math.round(s.x*W),y1:Math.round(s.y*H),x2:Math.round(x*W),y2:Math.round(y*H),duration:Math.max(120,Math.min(2000,Date.now()-s.t))});
      s=null;
    });
  </script>
</body>
</html>"""


def make_handler(auth_token: str, preferred_serial: str):
    class BridgeHandler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            sys.stderr.write(f"[bridge] {self.address_string()} - {format % args}\n")

        def _send(self, code: int, content_type: str, body: bytes):
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Auth-Token")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.end_headers()
            if body:
                self.wfile.write(body)

        def _send_json(self, code: int, data: dict):
            self._send(code, "application/json; charset=utf-8", json.dumps(data).encode("utf-8"))

        def _authorized(self, query: dict) -> bool:
            header_tok = self.headers.get("X-Auth-Token", "")
            query_tok = (query.get("token") or [""])[0]
            provided = header_tok or query_tok
            return hmac.compare_digest(provided.encode("utf-8"), auth_token.encode("utf-8"))

        def do_OPTIONS(self):
            self._send(204, "text/plain", b"")

        def do_GET(self):
            parsed = urlparse(self.path)
            if parsed.path in ("/", "/index.html"):
                self._send(200, "text/html; charset=utf-8", WEB_REMOTE_HTML.encode("utf-8"))
                return

            query = parse_qs(parsed.query)
            if not self._authorized(query):
                self._send_json(401, {"ok": False, "error": "Invalid token"})
                return

            if parsed.path == "/api/ping":
                try:
                    serial = detect_connected_device(preferred_serial)
                    if not serial:
                        self._send_json(503, {"ok": False, "error": "لا يوجد جهاز أندرويد متصل عبر ADB"})
                        return
                    w, h = get_screen_size(serial)
                    self._send_json(
                        200,
                        {"ok": True, "device": serial, "mode": "adb", "width": w, "height": h},
                    )
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": str(exc)})
                return

            self._send_json(404, {"ok": False, "error": "Not found"})

        def do_POST(self):
            parsed = urlparse(self.path)
            query = parse_qs(parsed.query)
            if not self._authorized(query):
                self._send_json(401, {"ok": False, "error": "Invalid token"})
                return

            if parsed.path != "/api/action":
                self._send_json(404, {"ok": False, "error": "Not found"})
                return

            length = clamp(self.headers.get("Content-Length", "0"), 0, MAX_BODY_BYTES)
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                payload = json.loads(raw.decode("utf-8"))
            except Exception:
                self._send_json(400, {"ok": False, "error": "Invalid JSON"})
                return

            action = str(payload.get("action", ""))
            shell_cmd = build_shell_command(action, payload)
            if not shell_cmd:
                self._send_json(400, {"ok": False, "error": f"Unsupported action: {action}"})
                return

            start = time.monotonic()
            try:
                serial = detect_connected_device(preferred_serial)
                if not serial:
                    self._send_json(503, {"ok": False, "error": "لا يوجد جهاز أندرويد متصل عبر ADB"})
                    return
                res = run_adb(["shell", shell_cmd], serial=serial, timeout=8)
                latency_ms = int((time.monotonic() - start) * 1000)
                if res.returncode == 0:
                    self._send_json(
                        200,
                        {"ok": True, "output": res.stdout.strip(), "latencyMs": latency_ms},
                    )
                else:
                    self._send_json(
                        500,
                        {
                            "ok": False,
                            "error": res.stderr.strip() or f"Exit {res.returncode}",
                            "latencyMs": latency_ms,
                        },
                    )
            except Exception as exc:
                latency_ms = int((time.monotonic() - start) * 1000)
                self._send_json(500, {"ok": False, "error": str(exc), "latencyMs": latency_ms})

    return BridgeHandler


def cmd_serve(args):
    token = args.token or secrets.token_hex(4)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(token, args.serial))
    lan_ip = get_lan_ip()
    print("=" * 56)
    print("  جسر محاكي الماوس (PC & Wireless ADB Bridge) يعمل الآن")
    print("=" * 56)
    print(f"  رابط USB (بعد adb reverse): http://127.0.0.1:{args.port}")
    print(f"  رابط Wi-Fi LAN:            http://{lan_ip}:{args.port}")
    print(f"  رمز المصادقة (Token):      {token}")
    print(f"  الجهاز المحدد (Serial):    {args.serial or 'تلقائي'}")
    print("=" * 56)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nتم إيقاف الجسر.")
        server.server_close()


def cmd_pair(args):
    print(f"جاري إقران الجهاز على {args.pair_addr}...")
    pair_res = run_adb(["pair", args.pair_addr, args.code], timeout=15)
    print(pair_res.stdout.strip() or pair_res.stderr.strip())
    if args.connect_addr:
        print(f"جاري الاتصال بـ {args.connect_addr}...")
        conn_res = run_adb(["connect", args.connect_addr], timeout=10)
        print(conn_res.stdout.strip() or conn_res.stderr.strip())


def cmd_usb_setup(args):
    print(f"تفعيل تمرير المنفذ tcp:{args.port}...")
    res = run_adb(["reverse", f"tcp:{args.port}", f"tcp:{args.port}"], serial=args.serial, timeout=8)
    print(res.stdout.strip() or res.stderr.strip() or "تم التفعيل بنجاح")


def main():
    parser = argparse.ArgumentParser(description="PC & Wireless ADB Bridge for mouse_macro")
    sub = parser.add_subparsers(dest="command")

    serve_p = sub.add_parser("serve", help="تشغيل خادم الجسر (الوضع الافتراضي)")
    serve_p.add_argument("--host", default="0.0.0.0")
    serve_p.add_argument("--port", type=int, default=8765)
    serve_p.add_argument("--serial", default="")
    serve_p.add_argument("--token", default="")

    pair_p = sub.add_parser("pair", help="إقران Android 11+ Wireless Debugging")
    pair_p.add_argument("--pair-addr", required=True, help="عنوان الإقران IP:PORT")
    pair_p.add_argument("--code", required=True, help="رمز الإقران المكون من 6 أرقام")
    pair_p.add_argument("--connect-addr", default="", help="عنوان الاتصال IP:PORT")

    usb_p = sub.add_parser("usb-setup", help="تفعيل adb reverse لتوصيل USB")
    usb_p.add_argument("--port", type=int, default=8765)
    usb_p.add_argument("--serial", default="")

    # Allow running directly with serve flags (e.g., python bridge.py --port 8765)
    argv = sys.argv[1:]
    if not argv or argv[0].startswith("-"):
        argv = ["serve"] + argv

    args = parser.parse_args(argv)
    if args.command == "pair":
        cmd_pair(args)
    elif args.command == "usb-setup":
        cmd_usb_setup(args)
    else:
        cmd_serve(args)


if __name__ == "__main__":
    main()
