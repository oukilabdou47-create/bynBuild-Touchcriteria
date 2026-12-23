package com.example.mouse_macro

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

class FloatingOverlayService : Service() {
    private var windowManager: WindowManager? = null
    private var containerView: LinearLayout? = null
    private var expandedPanel: LinearLayout? = null
    private var params: WindowManager.LayoutParams? = null
    private var isExpanded = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        startForegroundSafe()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            stopSelf()
            return
        }
        setupOverlay()
        isRunning = true
    }

    override fun onDestroy() {
        isRunning = false
        try {
            containerView?.let { windowManager?.removeView(it) }
        } catch (_: Exception) {
        }
        containerView = null
        expandedPanel = null
        windowManager = null
        super.onDestroy()
    }

    private fun startForegroundSafe() {
        val channelId = "mouse_macro_overlay"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                channelId,
                "الأزرار العائمة - محاكي الماوس",
                NotificationManager.IMPORTANCE_LOW
            )
            nm?.createNotificationChannel(channel)
        }
        val openIntent = Intent(this, MainActivity::class.java)
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("محاكي الماوس نشط")
            .setContentText("الزر العائم يعمل فوق التطبيقات")
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun setupOverlay() {
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 24
            y = 260
        }
        params = lp

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = 48f
                setColor(Color.argb(225, 22, 26, 38))
                setStroke(2, Color.argb(180, 124, 108, 255))
            }
            setPadding(16, 10, 16, 10)
        }

        val toggleBtn = makeChip("◉", Color.rgb(124, 108, 255))
        toggleBtn.setOnClickListener {
            isExpanded = !isExpanded
            expandedPanel?.visibility = if (isExpanded) View.VISIBLE else View.GONE
        }

        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            visibility = View.GONE
        }

        val backBtn = makeChip("رجوع", Color.WHITE)
        backBtn.setOnClickListener { onOverlayAction?.invoke("keyEvent", mapOf("keyCode" to 4)) }

        val homeBtn = makeChip("رئيسية", Color.WHITE)
        homeBtn.setOnClickListener { onOverlayAction?.invoke("keyEvent", mapOf("keyCode" to 3)) }

        val openBtn = makeChip("تطبيق", Color.rgb(96, 165, 250))
        openBtn.setOnClickListener {
            val intent = Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            startActivity(intent)
        }

        val closeBtn = makeChip("×", Color.rgb(248, 113, 113))
        closeBtn.setOnClickListener { stopSelf() }

        panel.addView(backBtn)
        panel.addView(homeBtn)
        panel.addView(openBtn)
        panel.addView(closeBtn)

        root.addView(toggleBtn)
        root.addView(panel)

        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        var moved = false

        toggleBtn.setOnTouchListener { v, event ->
            val currentParams = params ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = currentParams.x
                    initialY = currentParams.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - initialTouchX).toInt()
                    val dy = (event.rawY - initialTouchY).toInt()
                    if (kotlin.math.abs(dx) > 8 || kotlin.math.abs(dy) > 8) moved = true
                    currentParams.x = initialX + dx
                    currentParams.y = initialY + dy
                    windowManager?.updateViewLayout(root, currentParams)
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) v.performClick()
                    true
                }
                else -> false
            }
        }

        expandedPanel = panel
        containerView = root
        windowManager?.addView(root, lp)
    }

    private fun makeChip(label: String, textColor: Int): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(textColor)
            textSize = 13f
            setPadding(18, 10, 18, 10)
            isClickable = true
        }
    }

    companion object {
        private const val NOTIF_ID = 4401

        @Volatile
        var isRunning: Boolean = false

        @Volatile
        var onOverlayAction: ((action: String, args: Map<String, Any?>) -> Unit)? = null
    }
}
