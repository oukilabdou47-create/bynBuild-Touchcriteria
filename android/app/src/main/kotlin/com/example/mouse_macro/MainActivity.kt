package com.example.mouse_macro

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.DisplayMetrics
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku
import java.io.File
import java.net.Inet4Address
import java.net.NetworkInterface
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val methodChannelName = "mouse_macro/input"
    private val eventChannelName = "mouse_macro/events"
    private val shizukuReqCode = 1001

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newCachedThreadPool()
    private val bridgeClient = RemoteBridgeClient()

    private var eventSink: EventChannel.EventSink? = null
    private var activeMode: String = "auto"
    private var detectedLocalMode: String = "none"
    private var bridgeConfigured: Boolean = false

    private val localServer by lazy {
        LocalRemoteServer(
            actionHandler = { action, args -> executeWithBestBackend(action, args) },
            screenSizeProvider = { getScreenSizePair() },
            eventListener = { evt -> emitEvent(evt) }
        )
    }

    private val binderReceivedListener = Shizuku.OnBinderReceivedListener {
        emitEvent("shizuku_binder_received")
    }

    private val binderDeadListener = Shizuku.OnBinderDeadListener {
        emitEvent("shizuku_binder_dead")
    }

    private val permissionListener = Shizuku.OnRequestPermissionResultListener { reqCode, grantResult ->
        if (reqCode == shizukuReqCode) {
            if (grantResult == PackageManager.PERMISSION_GRANTED) {
                emitEvent("shizuku_granted")
            } else {
                emitEvent("shizuku_denied")
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        try {
            Shizuku.addBinderReceivedListenerSticky(binderReceivedListener)
            Shizuku.addBinderDeadListener(binderDeadListener)
            Shizuku.addRequestPermissionResultListener(permissionListener)
        } catch (_: Exception) {
        }

        FloatingOverlayService.onOverlayAction = { action, args ->
            executor.execute {
                executeWithBestBackend(action, args)
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result -> handleCall(call, result) }
    }

    override fun onDestroy() {
        try {
            Shizuku.removeBinderReceivedListener(binderReceivedListener)
            Shizuku.removeBinderDeadListener(binderDeadListener)
            Shizuku.removeRequestPermissionResultListener(permissionListener)
        } catch (_: Exception) {
        }
        FloatingOverlayService.onOverlayAction = null
        localServer.stop()
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun emitEvent(event: String) {
        mainHandler.post {
            try {
                eventSink?.success(event)
            } catch (_: Exception) {
            }
        }
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "detect" -> executor.execute {
                val info = detectAllEnvironments()
                postSuccess(result, info)
            }
            "requestShizukuPermission" -> {
                try {
                    if (!InputExecutor.isShizukuAlive()) {
                        result.success(false)
                    } else if (InputExecutor.hasShizukuPermission()) {
                        result.success(true)
                    } else {
                        Shizuku.requestPermission(shizukuReqCode)
                        result.success(true)
                    }
                } catch (e: Exception) {
                    result.error("SHIZUKU", e.message, null)
                }
            }
            "openShizukuApp" -> {
                val launch = packageManager.getLaunchIntentForPackage("moe.shizuku.manager")
                if (launch != null) {
                    startActivity(launch)
                    result.success(true)
                } else {
                    result.success(false)
                }
            }
            "setMode" -> {
                val mode = call.argument<String>("mode") ?: "auto"
                activeMode = mode
                result.success(activeMode)
            }
            "configureBridge" -> {
                val url = call.argument<String>("url") ?: ""
                val token = call.argument<String>("token") ?: ""
                bridgeClient.configure(url, token)
                bridgeConfigured = url.isNotBlank()
                saveTextFile("bridge_config.json", org.json.JSONObject().apply {
                    put("url", url)
                    put("token", token)
                }.toString())
                result.success(bridgeClient.getConfig())
            }
            "pingBridge" -> executor.execute {
                val url = call.argument<String>("url")
                val token = call.argument<String>("token")
                val ping = bridgeClient.ping(url, token)
                postSuccess(
                    result,
                    mapOf(
                        "ok" to ping.ok,
                        "latencyMs" to ping.latencyMs,
                        "device" to ping.device,
                        "mode" to ping.mode,
                        "error" to ping.error
                    )
                )
            }
            "startServer" -> executor.execute {
                val port = call.argument<Int>("port") ?: 8080
                val (ok, err) = localServer.start(port)
                postSuccess(
                    result,
                    mapOf(
                        "ok" to ok,
                        "error" to err,
                        "status" to buildServerStatus()
                    )
                )
            }
            "stopServer" -> {
                localServer.stop()
                result.success(buildServerStatus())
            }
            "regeneratePin" -> {
                val pin = localServer.regeneratePin()
                result.success(pin)
            }
            "serverStatus" -> result.success(buildServerStatus())
            "getScreenSize" -> {
                val (w, h) = getScreenSizePair()
                result.success(mapOf("width" to w, "height" to h))
            }
            "getLocalIp" -> executor.execute {
                postSuccess(result, getLocalIpv4Addresses())
            }
            "canDrawOverlays" -> {
                val ok = Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this)
                result.success(ok)
            }
            "requestOverlayPermission" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:$packageName")
                    )
                    startActivity(intent)
                }
                result.success(true)
            }
            "toggleOverlay" -> {
                val enable = call.argument<Boolean>("enable") ?: false
                if (enable) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        result.success(mapOf("running" to false, "needsPermission" to true))
                    } else {
                        val intent = Intent(this, FloatingOverlayService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(intent)
                        } else {
                            startService(intent)
                        }
                        result.success(mapOf("running" to true, "needsPermission" to false))
                    }
                } else {
                    stopService(Intent(this, FloatingOverlayService::class.java))
                    result.success(mapOf("running" to false, "needsPermission" to false))
                }
            }
            "overlayStatus" -> result.success(FloatingOverlayService.isRunning)
            "loadFile" -> {
                val name = call.argument<String>("name") ?: ""
                result.success(loadTextFile(name))
            }
            "saveFile" -> {
                val name = call.argument<String>("name") ?: ""
                val content = call.argument<String>("content") ?: ""
                saveTextFile(name, content)
                result.success(true)
            }
            "tap", "doubleTap", "longPress", "swipe", "scroll",
            "keyEvent", "keyCombo", "text", "notifications", "quickSettings" -> {
                val args = extractArgsMap(call.arguments)
                executor.execute {
                    val res = executeWithBestBackend(call.method, args)
                    if (res.ok) {
                        postSuccess(result, mapOf("ok" to true, "latencyMs" to res.latencyMs, "output" to res.output))
                    } else {
                        postError(result, "EXEC", res.error)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun detectAllEnvironments(): Map<String, Any> {
        val rootAvailable = InputExecutor.checkRoot()
        val shizukuInstalled = isPackageInstalled("moe.shizuku.manager")
        val shizukuRunning = InputExecutor.isShizukuAlive()
        val shizukuGranted = InputExecutor.hasShizukuPermission()
        detectedLocalMode = when {
            rootAvailable -> "root"
            shizukuRunning && shizukuGranted -> "shizuku"
            else -> "none"
        }

        // Restore saved bridge config if present
        if (!bridgeConfigured) {
            val raw = loadTextFile("bridge_config.json")
            if (raw.isNotBlank()) {
                try {
                    val j = org.json.JSONObject(raw)
                    val u = j.optString("url", "")
                    val t = j.optString("token", "")
                    if (u.isNotBlank()) {
                        bridgeClient.configure(u, t)
                        bridgeConfigured = true
                    }
                } catch (_: Exception) {
                }
            }
        }

        val (w, h) = getScreenSizePair()
        val ips = getLocalIpv4Addresses()

        return mapOf(
            "rootAvailable" to rootAvailable,
            "shizukuInstalled" to shizukuInstalled,
            "shizukuRunning" to shizukuRunning,
            "shizukuGranted" to shizukuGranted,
            "detectedLocalMode" to detectedLocalMode,
            "activeMode" to activeMode,
            "bridgeConfig" to bridgeClient.getConfig(),
            "server" to buildServerStatus(),
            "screenWidth" to w,
            "screenHeight" to h,
            "localIps" to ips,
            "overlayRunning" to FloatingOverlayService.isRunning,
            "canDrawOverlays" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(this))
        )
    }

    private fun executeWithBestBackend(action: String, args: Map<String, Any?>): ExecResult {
        return when (activeMode) {
            "root" -> InputExecutor.executeAction("root", action, args)
            "shizuku" -> InputExecutor.executeAction("shizuku", action, args)
            "wireless", "pc" -> bridgeClient.sendAction(action, args)
            "demo" -> ExecResult(ok = true, output = "demo", latencyMs = 1)
            else -> {
                // auto mode: prefer root -> shizuku -> bridge
                when {
                    detectedLocalMode == "root" -> InputExecutor.executeAction("root", action, args)
                    detectedLocalMode == "shizuku" -> InputExecutor.executeAction("shizuku", action, args)
                    bridgeConfigured -> bridgeClient.sendAction(action, args)
                    else -> ExecResult(
                        ok = false,
                        error = "لا يوجد اتصال نشط (فعّل Root أو Shizuku أو جسر اللاسلكي/البيسي)"
                    )
                }
            }
        }
    }

    private fun buildServerStatus(): Map<String, Any> = mapOf(
        "running" to localServer.isRunning(),
        "port" to localServer.port,
        "pin" to localServer.pin,
        "lastClient" to localServer.lastClient,
        "handledRequests" to localServer.handledRequests,
        "localIps" to getLocalIpv4Addresses()
    )

    private fun getScreenSizePair(): Pair<Int, Int> {
        return try {
            val wm = getSystemService(WINDOW_SERVICE) as WindowManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = wm.currentWindowMetrics.bounds
                Pair(bounds.width(), bounds.height())
            } else {
                val dm = DisplayMetrics()
                @Suppress("DEPRECATION")
                wm.defaultDisplay.getRealMetrics(dm)
                Pair(dm.widthPixels, dm.heightPixels)
            }
        } catch (_: Exception) {
            Pair(1080, 2400)
        }
    }

    private fun getLocalIpv4Addresses(): List<String> {
        val result = mutableListOf<String>()
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return result
            for (ni in interfaces) {
                if (!ni.isUp || ni.isLoopback) continue
                for (addr in ni.inetAddresses) {
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        addr.hostAddress?.let { result.add(it) }
                    }
                }
            }
        } catch (_: Exception) {
        }
        return result
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        return try {
            packageManager.getPackageInfo(pkg, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun sanitizeFileName(raw: String): String {
        return raw.replace(Regex("[^a-zA-Z0-9._-]"), "_")
    }

    private fun loadTextFile(name: String): String {
        if (name.isBlank()) return ""
        return try {
            val file = File(filesDir, sanitizeFileName(name))
            if (file.exists()) file.readText(Charsets.UTF_8) else ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun saveTextFile(name: String, content: String) {
        if (name.isBlank()) return
        try {
            val file = File(filesDir, sanitizeFileName(name))
            file.writeText(content, Charsets.UTF_8)
        } catch (_: Exception) {
        }
    }

    private fun extractArgsMap(raw: Any?): Map<String, Any?> {
        if (raw is Map<*, *>) {
            val map = mutableMapOf<String, Any?>()
            raw.forEach { (k, v) ->
                if (k is String) map[k] = v
            }
            return map
        }
        return emptyMap()
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }
}
