package com.safedrive.safedrive

import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Crash countdown over the lock screen — switched on only while an
        // emergency is running, so the app never shows over the lock screen
        // in normal use.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safedrive/lockscreen")
            .setMethodCallHandler { call, result ->
                if (call.method == "showOverLockScreen") {
                    val on = call.arguments as? Boolean ?: false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(on)
                        setTurnScreenOn(on)
                    } else {
                        @Suppress("DEPRECATION")
                        val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                        if (on) window.addFlags(flags) else window.clearFlags(flags)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }
}
