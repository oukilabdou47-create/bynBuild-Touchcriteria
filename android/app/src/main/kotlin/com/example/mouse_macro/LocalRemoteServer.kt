package com.example.mouse_macro

import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class LocalRemoteServer(
    private val actionHandler: (action: String, args: Map<String, Any?>) -> ExecResult,
    private val screenSizeProvider: () -> Pair<Int, Int>,
    private val eventListener: (String) -> Unit
) {
    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null
    private var workerPool: ExecutorService? = null
    private var acceptThread: Thread? = null

    @Volatile
    var port: Int = 8080
        private set

    @Volatile
    var pin: String = generatePin()
        private set

    @Volatile
    var lastClient: String = ""
        private set

    @Volatile
    var handledRequests: Int = 0
        private set

    fun isRunning(): Boolean = running.get()

    fun regeneratePin(): String {
        pin = generatePin()
        return pin
    }

    fun start(listenPort: Int = 8080): Pair<Boolean, String> {
        if (running.get()) return Pair(true, "الخادم يعمل بالفعل على المنفذ $port")
        val safePort = listenPort.coerceIn(1024, 65535)
        return try {
            val socket = ServerSocket()
            socket.reuseAddress = true
            socket.bind(InetSocketAddress("0.0.0.0", safePort), 16)
            serverSocket = socket
            port = safePort
            workerPool = Executors.newFixedThreadPool(4)
            running.set(true)
            acceptThread = Thread {
                while (running.get()) {
                    try {
                        val client = socket.accept()
                        workerPool?.execute { handleClient(client) }
                    } catch (_: Exception) {
                        if (running.get()) {
                            // Transient accept error
                        }
                    }
                }
            }.apply {
                name = "LocalRemoteServer-Accept"
                isDaemon = true
                start()
            }
            eventListener("server_started")
            Pair(true, "")
        } catch (e: Exception) {
            running.set(false)
            serverSocket = null
            Pair(false, e.message ?: "تعذّر تشغيل الخادم")
        }
    }

    fun stop() {
        running.set(false)
        try {
            serverSocket?.close()
        } catch (_: Exception) {
        }
        serverSocket = null
        workerPool?.shutdownNow()
        workerPool = null
        acceptThread = null
        eventListener("server_stopped")
    }

    private fun handleClient(socket: Socket) {
        socket.use { client ->
            try {
                client.soTimeout = 6000
                val input = BufferedInputStream(client.getInputStream())
                val requestLine = readLineAscii(input) ?: return
                val parts = requestLine.split(" ")
                if (parts.size < 2) return
                val method = parts[0].uppercase()
                val rawTarget = parts[1]
                val path = rawTarget.substringBefore("?")
                val query = rawTarget.substringAfter("?", "")

                val headers = mutableMapOf<String, String>()
                while (true) {
                    val line = readLineAscii(input) ?: break
                    if (line.isEmpty()) break
                    val idx = line.indexOf(":")
                    if (idx > 0) {
                        headers[line.substring(0, idx).trim().lowercase()] =
                            line.substring(idx + 1).trim()
                    }
                }

                if (method == "OPTIONS") {
                    sendResponse(client.getOutputStream(), 204, "text/plain", "")
                    return
                }

                val contentLength = (headers["content-length"]?.toIntOrNull() ?: 0)
                    .coerceIn(0, MAX_BODY_BYTES)
                val body = if (contentLength > 0) {
                    val buf = ByteArray(contentLength)
                    var readTotal = 0
                    while (readTotal < contentLength) {
                        val r = input.read(buf, readTotal, contentLength - readTotal)
                        if (r <= 0) break
                        readTotal += r
                    }
                    String(buf, 0, readTotal, Charsets.UTF_8)
                } else {
                    ""
                }

                if (method == "GET" && (path == "/" || path == "/index.html")) {
                    sendResponse(
                        client.getOutputStream(),
                        200,
                        "text/html; charset=utf-8",
                        buildWebRemoteHtml()
                    )
                    return
                }

                // All API endpoints require valid PIN token
                val providedToken = headers["x-auth-token"] ?: extractQueryParam(query, "token") ?: ""
                if (!constantTimeEquals(providedToken, pin)) {
                    sendJson(client.getOutputStream(), 401, JSONObject().put("ok", false).put("error", "رمز PIN غير صحيح"))
                    return
                }

                lastClient = client.inetAddress?.hostAddress ?: ""
                handledRequests++

                when {
                    method == "GET" && path == "/api/ping" -> {
                        val (w, h) = screenSizeProvider()
                        sendJson(
                            client.getOutputStream(),
                            200,
                            JSONObject()
                                .put("ok", true)
                                .put("width", w)
                                .put("height", h)
                                .put("mode", "phone_server")
                        )
                    }
                    method == "POST" && path == "/api/action" -> {
                        val json = try {
                            JSONObject(body)
                        } catch (_: Exception) {
                            sendJson(client.getOutputStream(), 400, JSONObject().put("ok", false).put("error", "JSON غير صالح"))
                            return
                        }
                        val action = json.optString("action", "")
                        if (action.isEmpty()) {
                            sendJson(client.getOutputStream(), 400, JSONObject().put("ok", false).put("error", "action مفقود"))
                            return
                        }
                        val args = mutableMapOf<String, Any?>()
                        val keys = json.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            if (k != "action") {
                                val v = json.get(k)
                                if (v is org.json.JSONArray) {
                                    args[k] = (0 until v.length()).map { v.get(it) }
                                } else {
                                    args[k] = v
                                }
                            }
                        }
                        val res = actionHandler(action, args)
                        val out = JSONObject()
                            .put("ok", res.ok)
                            .put("latencyMs", res.latencyMs)
                        if (res.ok) out.put("output", res.output)
                        else out.put("error", res.error)
                        sendJson(client.getOutputStream(), if (res.ok) 200 else 500, out)
                    }
                    else -> sendJson(client.getOutputStream(), 404, JSONObject().put("ok", false).put("error", "Not found"))
                }
            } catch (_: Exception) {
                // Ignore broken client pipe
            }
        }
    }

    private fun readLineAscii(input: BufferedInputStream): String? {
        val out = ByteArrayOutputStream()
        var b = input.read()
        if (b == -1) return null
        while (b != -1) {
            if (b == '\n'.code) break
            if (b != '\r'.code) out.write(b)
            if (out.size() > 8192) break
            b = input.read()
        }
        return out.toString(Charsets.ISO_8859_1.name())
    }

    private fun sendJson(out: OutputStream, status: Int, json: JSONObject) {
        sendResponse(out, status, "application/json; charset=utf-8", json.toString())
    }

    private fun sendResponse(out: OutputStream, status: Int, contentType: String, body: String) {
        val statusText = when (status) {
            200 -> "OK"
            204 -> "No Content"
            400 -> "Bad Request"
            401 -> "Unauthorized"
            404 -> "Not Found"
            else -> "Error"
        }
        val bytes = body.toByteArray(Charsets.UTF_8)
        val header = buildString {
            append("HTTP/1.1 $status $statusText\r\n")
            append("Content-Type: $contentType\r\n")
            append("Content-Length: ${bytes.size}\r\n")
            append("Access-Control-Allow-Origin: *\r\n")
            append("Access-Control-Allow-Headers: Content-Type, X-Auth-Token\r\n")
            append("Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n")
            append("Connection: close\r\n\r\n")
        }
        out.write(header.toByteArray(Charsets.ISO_8859_1))
        if (bytes.isNotEmpty()) out.write(bytes)
        out.flush()
    }

    private fun extractQueryParam(query: String, key: String): String? {
        if (query.isEmpty()) return null
        for (pair in query.split("&")) {
            val idx = pair.indexOf("=")
            if (idx > 0 && pair.substring(0, idx) == key) {
                return java.net.URLDecoder.decode(pair.substring(idx + 1), "UTF-8")
            }
        }
        return null
    }

    private fun constantTimeEquals(a: String, b: String): Boolean {
        return MessageDigest.isEqual(
            a.toByteArray(Charsets.UTF_8),
            b.toByteArray(Charsets.UTF_8)
        )
    }

    private fun generatePin(): String {
        val num = SecureRandom().nextInt(900000) + 100000
        return num.toString()
    }

    private fun buildWebRemoteHtml(): String = """
        <!doctype html>
        <html lang="ar" dir="rtl">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width,initial-scale=1" />
          <title>تحكم عن بُعد - محاكي الماوس</title>
          <style>
            :root { color-scheme: dark; --bg:#0f1117; --card:#191c26; --accent:#7c6cff; --txt:#f1f3f9; --muted:#9aa1b2; --ok:#22c55e; --err:#ef4444; }
            * { box-sizing:border-box; }
            body { margin:0; font-family:system-ui,-apple-system,sans-serif; background:var(--bg); color:var(--txt); padding:16px; }
            .wrap { max-width:540px; margin:0 auto; display:flex; flex-direction:column; gap:12px; }
            .card { background:var(--card); border:1px solid #262b3a; border-radius:16px; padding:14px; }
            h1 { margin:0 0 8px; font-size:18px; }
            .row { display:flex; gap:8px; flex-wrap:wrap; align-items:center; }
            input, button { border-radius:12px; border:1px solid #31374a; background:#12151e; color:var(--txt); padding:10px 12px; font-size:14px; }
            input { flex:1; min-width:120px; }
            button { cursor:pointer; background:#232838; font-weight:600; }
            button.primary { background:var(--accent); border-color:var(--accent); }
            button:active { transform:scale(0.97); }
            #pad { height:260px; border:2px dashed #394058; border-radius:16px; display:flex; align-items:center; justify-content:center; color:var(--muted); user-select:none; touch-action:none; background:radial-gradient(circle at center,#1d2233,#131620); }
            #status { font-size:13px; color:var(--muted); }
          </style>
        </head>
        <body>
          <div class="wrap">
            <div class="card">
              <h1>محاكي الماوس — التحكم اللاسلكي</h1>
              <div class="row">
                <input id="pin" placeholder="أدخل رمز PIN المكون من 6 أرقام" />
                <button class="primary" onclick="ping()">اتصال</button>
              </div>
              <div id="status" style="margin-top:8px;">غير متصل</div>
            </div>
            <div class="card">
              <div id="pad">اضغط أو اسحب هنا للنقر/التمرير على الهاتف</div>
              <div class="row" style="margin-top:10px;">
                <button onclick="key(4)">رجوع</button>
                <button onclick="key(3)">الرئيسية</button>
                <button onclick="key(187)">الأخيرة</button>
                <button onclick="key(24)">صوت +</button>
                <button onclick="key(25)">صوت -</button>
                <button onclick="key(26)">طاقة</button>
              </div>
            </div>
            <div class="card">
              <div class="row">
                <input id="txt" placeholder="اكتب نصاً إنجليزياً لإرساله..." />
                <button class="primary" onclick="sendText()">إرسال</button>
              </div>
            </div>
          </div>
          <script>
            let screenW = 1080, screenH = 2400;
            const statusEl = document.getElementById('status');
            const pinEl = document.getElementById('pin');
            const pad = document.getElementById('pad');
            const saved = localStorage.getItem('mm_pin'); if (saved) pinEl.value = saved;
            function headers() { return { 'Content-Type':'application/json', 'X-Auth-Token': pinEl.value.trim() }; }
            async function ping() {
              try {
                const r = await fetch('/api/ping', { headers: headers() });
                const j = await r.json();
                if (!r.ok || !j.ok) throw new Error(j.error || r.status);
                screenW = j.width || 1080; screenH = j.height || 2400;
                localStorage.setItem('mm_pin', pinEl.value.trim());
                statusEl.style.color = '#22c55e';
                statusEl.textContent = 'متصل (' + screenW + '×' + screenH + ')';
              } catch (e) {
                statusEl.style.color = '#ef4444';
                statusEl.textContent = 'فشل الاتصال: ' + e.message;
              }
            }
            async function act(payload) {
              try {
                const r = await fetch('/api/action', { method:'POST', headers: headers(), body: JSON.stringify(payload) });
                const j = await r.json();
                if (!r.ok || !j.ok) throw new Error(j.error || r.status);
                statusEl.style.color = '#22c55e';
                statusEl.textContent = 'تم (' + payload.action + ') · ' + (j.latencyMs || 0) + 'ms';
              } catch (e) {
                statusEl.style.color = '#ef4444';
                statusEl.textContent = 'خطأ: ' + e.message;
              }
            }
            function key(code) { act({ action:'keyEvent', keyCode: code }); }
            function sendText() {
              const t = document.getElementById('txt').value;
              if (t) act({ action:'text', text: t });
            }
            let start = null;
            pad.addEventListener('pointerdown', (e) => {
              const r = pad.getBoundingClientRect();
              start = { x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height, t: Date.now() };
            });
            pad.addEventListener('pointerup', (e) => {
              if (!start) return;
              const r = pad.getBoundingClientRect();
              const end = { x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height };
              const dx = end.x - start.x, dy = end.y - start.y;
              const dist = Math.hypot(dx, dy);
              const dt = Math.max(120, Math.min(2000, Date.now() - start.t));
              if (dist < 0.04) {
                act({ action:'tap', x: Math.round(end.x * screenW), y: Math.round(end.y * screenH) });
              } else {
                act({
                  action:'swipe',
                  x1: Math.round(start.x * screenW), y1: Math.round(start.y * screenH),
                  x2: Math.round(end.x * screenW), y2: Math.round(end.y * screenH),
                  duration: dt
                });
              }
              start = null;
            });
          </script>
        </body>
        </html>
    """.trimIndent()

    companion object {
        private const val MAX_BODY_BYTES = 16 * 1024
    }
}
