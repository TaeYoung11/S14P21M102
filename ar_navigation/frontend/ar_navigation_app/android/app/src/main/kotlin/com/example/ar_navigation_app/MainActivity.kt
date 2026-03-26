package com.example.ar_navigation_app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.Intent

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.ar_navigation_app/unity"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "launchUnityAR") {
                    val startLat = call.argument<Double>("startLat") ?: 0.0
                    val startLon = call.argument<Double>("startLon") ?: 0.0
                    val endLat = call.argument<Double>("endLat") ?: 0.0
                    val endLon = call.argument<Double>("endLon") ?: 0.0

                    val intent = Intent(
                        this,
                        Class.forName("com.unity3d.player.UnityPlayerActivity")
                    )
                    intent.putExtra("startLat", startLat)
                    intent.putExtra("startLon", startLon)
                    intent.putExtra("endLat", endLat)
                    intent.putExtra("endLon", endLon)
                    startActivity(intent)

                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }
}
