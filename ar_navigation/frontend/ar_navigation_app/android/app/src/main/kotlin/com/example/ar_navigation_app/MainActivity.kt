package com.example.ar_navigation_app

import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val UNITY_CHANNEL = "com.example.ar_navigation_app/unity"
    private val UNITY_EVENT_CHANNEL = "com.example.ar_navigation_app/unity_events"
    private var unityEventSink: EventChannel.EventSink? = null
    private val FOREGROUND_CHANNEL = "com.example.ar_navigation_app/foreground"
    private val ALIGHTING_CHANNEL_ID = "alighting_alarm"
    private val ALIGHTING_NOTIFICATION_ID = 5001

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Unity 이벤트 전송용 EventChannel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, UNITY_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    unityEventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    unityEventSink = null
                }
            })

        // Unity AR 호출용 MethodChannel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UNITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "launchUnityAR" -> {
                        try {
                            val startLat = call.argument<Double>("startLat") ?: 0.0
                            val startLon = call.argument<Double>("startLon") ?: 0.0
                            val endLat = call.argument<Double>("endLat") ?: 0.0
                            val endLon = call.argument<Double>("endLon") ?: 0.0
                            val waypointsJson = call.argument<String>("waypoints") ?: "[]"

                            // 즉시 로딩 시작 이벤트 전송
                            unityEventSink?.success("unityLoading")

                            val unityClass = Class.forName("com.unity3d.player.UnityPlayerActivity")
                            val intent = Intent(this, unityClass)
                            intent.putExtra("startLat", startLat)
                            intent.putExtra("startLon", startLon)
                            intent.putExtra("endLat", endLat)
                            intent.putExtra("endLon", endLon)
                            intent.putExtra("waypointsJson", waypointsJson)
                            startActivity(intent)

                            // 7.5초 후 Unity 준비 완료 이벤트 전송
                            Handler(Looper.getMainLooper()).postDelayed({
                                unityEventSink?.success("unityReady")
                            }, 4500)

                            result.success(true)
                        } catch (e: Exception) {
                            android.util.Log.e("MainActivity", "Unity AR 실행 실패", e)
                            result.error("UNITY_LAUNCH_FAILED", "Failed to launch Unity AR: ${e.message}", null)
                        }
                    }
                    "warmUpUnityAR" -> {
                        try {
                            android.util.Log.d("MainActivity", "Warm up Unity AR process requested")
                            val unityClass = Class.forName("com.unity3d.player.UnityPlayerActivity")
                            val intent = Intent(this, unityClass)
                            intent.putExtra("warmup", true) // 웜업 모드 플래그
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            android.util.Log.w("MainActivity", "Unity warm up failed: ${e.message}")
                            result.success(false)
                        }
                    }
                    else -> {
                        result.notImplemented()
                    }
                }
            }

        // 포그라운드 알림용 MethodChannel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FOREGROUND_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bringToForeground" -> {
                        bringToForeground()
                        result.success(true)
                    }
                    "showAlightingAlarm" -> {
                        val destination = call.argument<String>("destination") ?: "도착지"
                        showAlightingAlarm(destination)
                        result.success(true)
                    }
                    "dismissAlightingAlarm" -> {
                        dismissAlightingAlarm()
                        result.success(true)
                    }
                    "clearLockScreenFlags" -> {
                        clearLockScreenFlags()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("show_alighting", false)) {
            intent.removeExtra("show_alighting")
            dismissAlightingAlarm()
        }
    }

    // 알람처럼 잠금화면 위에 전체 화면 알림 표시
    private fun showAlightingAlarm(destination: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureAlightingChannel(nm)

        bringToForeground()

        val fullScreenIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            putExtra("show_alighting", true)
        }
        val fullScreenPi = PendingIntent.getActivity(
            this, ALIGHTING_NOTIFICATION_ID, fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, ALIGHTING_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("하차 알림")
            .setContentText("'${destination}'에 도착했습니다. 안전하게 하차하세요.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setFullScreenIntent(fullScreenPi, true)
            .setAutoCancel(true)
            .setOngoing(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()

        nm.notify(ALIGHTING_NOTIFICATION_ID, notification)
    }

    private fun dismissAlightingAlarm() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ALIGHTING_NOTIFICATION_ID)
    }

    private fun ensureAlightingChannel(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (nm.getNotificationChannel(ALIGHTING_CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                ALIGHTING_CHANNEL_ID,
                "하차 알림",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "목적지 도착 시 전체 화면 하차 알림"
                lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
                setBypassDnd(true)
                enableVibration(true)
            }
            nm.createNotificationChannel(channel)
        }
    }

    /// 잠금화면 위 표시 플래그를 해제하여 이후 화면이 정상 동작하도록 합니다.
    private fun clearLockScreenFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(false)
            setTurnScreenOn(false)
        } else {
            @Suppress("DEPRECATION")
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
    }

    private fun bringToForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            km.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                        WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (!pm.isInteractive) {
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.FULL_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                "ar_navigation_app:arrival_wakelock"
            )
            wl.acquire(5000L)
        }

        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
        }
        startActivity(intent)
    }
}