package com.example.mouse_macro

import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

data class BridgePingResult(
    val ok: Boolean,
    val latencyMs: Long = 0L,
    val device: String = "",
    val mode: String = "",
    val error: String = ""
)

class RemoteBridgeClient {
    @Volatile
    private var baseUrl: String = "http://127.0.0.1:8765"

    @Volatile
    private var token: String = ""

    fun configure(url: String, authToken: String) {
        val normalized = url.trim().trimEnd('/')
        if (normalized.startsWith("http://") || normalized.startsWith("https://")) {
            baseUrl = normalized
        } else if (normalized.isNotEmpty()) {
            baseUrl = "http://$normalized"
        }
        token = authToken.trim()
    }

    fun getConfig(): Map<String, String> = mapOf(
        "url" to baseUrl,
        "token" to token
    )

    fun ping(overrideUrl: String? = null, overrideToken: String? = null): BridgePingResult {
        val targetBase = normalizeUrl(overrideUrl ?: baseUrl)
        val targetToken = (overrideToken ?: token).trim()
        val start = System.currentTimeMillis()
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL("$targetBase/api/ping").openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 3500
                readTimeout = 3500
                if (targetToken.isNotEmpty()) {
                    setRequestProperty("X-Auth-Token", targetToken)
                }
            }
            val code = conn.responseCode
            val body = readBody(conn, code in 200..299)
            val latency = System.currentTimeMillis() - start
            if (code in 200..299) {
                val json = try { JSONObject(body) } catch (_: Exception) { JSONObject() }
                BridgePingResult(
                    ok = json.optBoolean("ok", true),
                    latencyMs = latency,
                    device = json.optString("device", ""),
                    mode = json.optString("mode", "adb")
                )
            } else {
                BridgePingResult(
                    ok = false,
                    latencyMs = latency,
                    error = if (code == 401) "رمز المصادقة (Token) غير صحيح" else "HTTP $code: $body"
                )
            }
        } catch (e: Exception) {
            BridgePingResult(
                ok = false,
                latencyMs = System.currentTimeMillis() - start,
                error = e.message ?: "تعذّر الاتصال بالجسر"
            )
        } finally {
            conn?.disconnect()
        }
    }

    fun sendAction(action: String, args: Map<String, Any?>): ExecResult {
        val start = System.currentTimeMillis()
        var conn: HttpURLConnection? = null
        return try {
            val payload = JSONObject()
            payload.put("action", action)
            args.forEach { (k, v) ->
                when (v) {
                    is List<*> -> payload.put(k, JSONArray(v))
                    else -> payload.put(k, v)
                }
            }

            conn = (URL("$baseUrl/api/action").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 4000
                readTimeout = 8000
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                if (token.isNotEmpty()) {
                    setRequestProperty("X-Auth-Token", token)
                }
            }

            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload.toString())
                writer.flush()
            }

            val code = conn.responseCode
            val body = readBody(conn, code in 200..299)
            val latency = System.currentTimeMillis() - start

            if (code in 200..299) {
                val json = try { JSONObject(body) } catch (_: Exception) { JSONObject() }
                if (json.optBoolean("ok", true)) {
                    ExecResult(ok = true, output = json.optString("output", ""), latencyMs = latency)
                } else {
                    ExecResult(ok = false, error = json.optString("error", "خطأ غير معروف من الجسر"), latencyMs = latency)
                }
            } else {
                val msg = if (code == 401) "رمز المصادقة (Token) غير صحيح" else "HTTP $code: $body"
                ExecResult(ok = false, error = msg, latencyMs = latency)
            }
        } catch (e: Exception) {
            ExecResult(
                ok = false,
                error = e.message ?: "فشل الإرسال إلى الجسر",
                latencyMs = System.currentTimeMillis() - start
            )
        } finally {
            conn?.disconnect()
        }
    }

    private fun normalizeUrl(raw: String): String {
        val trimmed = raw.trim().trimEnd('/')
        return when {
            trimmed.startsWith("http://") || trimmed.startsWith("https://") -> trimmed
            else -> "http://$trimmed"
        }
    }

    private fun readBody(conn: HttpURLConnection, ok: Boolean): String {
        val stream = (if (ok) conn.inputStream else conn.errorStream) ?: return ""
        return try {
            BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
        } catch (_: Exception) {
            ""
        }
    }
}
