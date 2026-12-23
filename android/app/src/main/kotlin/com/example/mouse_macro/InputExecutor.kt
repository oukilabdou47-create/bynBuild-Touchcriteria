package com.example.mouse_macro

import android.content.pm.PackageManager
import rikka.shizuku.Shizuku
import java.io.BufferedReader
import java.io.InputStreamReader
import java.util.concurrent.TimeUnit

data class ExecResult(
    val ok: Boolean,
    val output: String = "",
    val error: String = "",
    val latencyMs: Long = 0L
)

object InputExecutor {
    private const val MAX_COORD = 10000
    private const val MAX_DURATION_MS = 10000
    private const val MAX_KEYCODE = 1000
    private const val CMD_TIMEOUT_SECONDS = 8L

    fun clampCoord(v: Int): Int = v.coerceIn(0, MAX_COORD)
    fun clampDuration(v: Int): Int = v.coerceIn(1, MAX_DURATION_MS)
    fun clampKeyCode(v: Int): Int = v.coerceIn(0, MAX_KEYCODE)

    /**
     * Escapes ASCII text for Android `input text` wrapped in POSIX single quotes.
     * Spaces are encoded as `%s` because `input text` treats raw spaces as delimiters.
     */
    fun buildSafeInputTextCommand(raw: String): String {
        val cleaned = raw
            .replace("\u0000", "")
            .replace("\r", "")
            .replace("\n", "")
        val encoded = cleaned.replace(" ", "%s")
        val posixEscaped = encoded.replace("'", "'\"'\"'")
        return "input text '$posixEscaped'"
    }

    fun checkRoot(): Boolean {
        return try {
            val process = Runtime.getRuntime().exec(arrayOf("su", "-c", "id"))
            val output = drainStream(process.inputStream)
            drainStream(process.errorStream)
            val finished = process.waitFor(3, TimeUnit.SECONDS)
            if (!finished) {
                process.destroyForcibly()
                return false
            }
            output.contains("uid=0")
        } catch (_: Exception) {
            false
        }
    }

    fun isShizukuAlive(): Boolean {
        return try {
            Shizuku.pingBinder()
        } catch (_: Exception) {
            false
        }
    }

    fun hasShizukuPermission(): Boolean {
        return try {
            if (!isShizukuAlive()) return false
            if (Shizuku.isPreV11()) return false
            Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (_: Exception) {
            false
        }
    }

    private fun openShizukuProcess(cmd: String): Process {
        val method = Shizuku::class.java.getDeclaredMethod(
            "newProcess",
            Array<String>::class.java,
            Array<String>::class.java,
            String::class.java
        )
        method.isAccessible = true
        return method.invoke(null, arrayOf("sh", "-c", cmd), null, null) as Process
    }

    fun executeCommand(mode: String, cmd: String): ExecResult {
        val start = System.currentTimeMillis()
        var process: Process? = null
        return try {
            process = when (mode) {
                "root" -> Runtime.getRuntime().exec(arrayOf("su", "-c", cmd))
                "shizuku" -> {
                    if (!hasShizukuPermission()) {
                        return ExecResult(
                            ok = false,
                            error = "Shizuku غير جاهز أو لم يُمنح الإذن",
                            latencyMs = System.currentTimeMillis() - start
                        )
                    }
                    openShizukuProcess(cmd)
                }
                else -> return ExecResult(
                    ok = false,
                    error = "وضع التنفيذ المحلي غير مدعوم: $mode",
                    latencyMs = System.currentTimeMillis() - start
                )
            }

            val stdout = StringBuilder()
            val stderr = StringBuilder()
            val outThread = Thread {
                stdout.append(drainStream(process.inputStream))
            }
            val errThread = Thread {
                stderr.append(drainStream(process.errorStream))
            }
            outThread.start()
            errThread.start()

            val finished = process.waitFor(CMD_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            if (!finished) {
                process.destroyForcibly()
                outThread.join(500)
                errThread.join(500)
                return ExecResult(
                    ok = false,
                    error = "انتهت مهلة تنفيذ الأمر",
                    latencyMs = System.currentTimeMillis() - start
                )
            }

            outThread.join(1000)
            errThread.join(1000)
            val exitCode = process.exitValue()
            val latency = System.currentTimeMillis() - start
            if (exitCode == 0) {
                ExecResult(ok = true, output = stdout.toString().trim(), latencyMs = latency)
            } else {
                val errMsg = stderr.toString().trim().ifEmpty { "Exit code $exitCode" }
                ExecResult(ok = false, error = errMsg, latencyMs = latency)
            }
        } catch (e: Exception) {
            process?.destroyForcibly()
            ExecResult(
                ok = false,
                error = e.message ?: e.toString(),
                latencyMs = System.currentTimeMillis() - start
            )
        }
    }

    fun executeAction(mode: String, action: String, args: Map<String, Any?>): ExecResult {
        val cmd = buildShellCommand(action, args)
            ?: return ExecResult(ok = false, error = "إجراء غير مدعوم: $action")
        return executeCommand(mode, cmd)
    }

    fun buildShellCommand(action: String, args: Map<String, Any?>): String? {
        fun intArg(key: String, def: Int): Int {
            val raw = args[key]
            return when (raw) {
                is Number -> raw.toInt()
                is String -> raw.toIntOrNull() ?: def
                else -> def
            }
        }

        return when (action) {
            "tap" -> {
                val x = clampCoord(intArg("x", 0))
                val y = clampCoord(intArg("y", 0))
                "input tap $x $y"
            }
            "doubleTap" -> {
                val x = clampCoord(intArg("x", 0))
                val y = clampCoord(intArg("y", 0))
                "input tap $x $y && sleep 0.08 && input tap $x $y"
            }
            "longPress" -> {
                val x = clampCoord(intArg("x", 0))
                val y = clampCoord(intArg("y", 0))
                val dur = clampDuration(intArg("duration", 600))
                "input swipe $x $y $x $y $dur"
            }
            "swipe" -> {
                val x1 = clampCoord(intArg("x1", 0))
                val y1 = clampCoord(intArg("y1", 0))
                val x2 = clampCoord(intArg("x2", 0))
                val y2 = clampCoord(intArg("y2", 0))
                val dur = clampDuration(intArg("duration", 300))
                "input swipe $x1 $y1 $x2 $y2 $dur"
            }
            "scroll" -> {
                val x = clampCoord(intArg("x", 540))
                val y = clampCoord(intArg("y", 1000))
                val dy = intArg("dy", -300).coerceIn(-2000, 2000)
                val endY = clampCoord(y + dy)
                val dur = clampDuration(intArg("duration", 180))
                "input swipe $x $y $x $endY $dur"
            }
            "keyEvent" -> {
                val keyCode = clampKeyCode(intArg("keyCode", 4))
                "input keyevent $keyCode"
            }
            "keyCombo" -> {
                val rawKeys = args["keys"]
                val keys = when (rawKeys) {
                    is List<*> -> rawKeys.mapNotNull {
                        when (it) {
                            is Number -> clampKeyCode(it.toInt())
                            is String -> it.toIntOrNull()?.let(::clampKeyCode)
                            else -> null
                        }
                    }
                    else -> emptyList()
                }
                if (keys.isEmpty()) return null
                "input keycombination ${keys.joinToString(" ")}"
            }
            "text" -> {
                val text = (args["text"] as? String) ?: ""
                if (text.isEmpty()) return null
                buildSafeInputTextCommand(text)
            }
            "notifications" -> "cmd statusbar expand-notifications"
            "quickSettings" -> "cmd statusbar expand-settings"
            else -> null
        }
    }

    private fun drainStream(stream: java.io.InputStream): String {
        return try {
            BufferedReader(InputStreamReader(stream)).use { it.readText() }
        } catch (_: Exception) {
            ""
        }
    }
}
