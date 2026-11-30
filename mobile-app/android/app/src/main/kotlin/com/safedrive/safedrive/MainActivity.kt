package com.safedrive.safedrive

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.view.WindowManager
import androidx.core.content.ContextCompat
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

        // Automatic emergency SMS + phone call from the phone's own SIM
        // (DeviceSmsDispatcher on the Dart side). Every method answers with
        // null on success or an error message string.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safedrive/telephony")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasTelephony" -> result.success(
                        packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)
                    )
                    "sendSms" -> {
                        val phone = call.argument<String>("phone") ?: ""
                        val message = call.argument<String>("message") ?: ""
                        sendSms(phone, message) { error -> result.success(error) }
                    }
                    "call" -> result.success(placeCall(call.argument<String>("phone") ?: ""))
                    else -> result.notImplemented()
                }
            }
    }

    private fun granted(permission: String) =
        ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

    private fun smsManager(): SmsManager =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(SmsManager::class.java)
        } else {
            @Suppress("DEPRECATION")
            SmsManager.getDefault()
        }

    /** Sends [message] (split into parts if long) and reports the radio's result. */
    private fun sendSms(phone: String, message: String, done: (String?) -> Unit) {
        if (phone.isBlank()) return done("no phone number")
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) {
            return done("this device cannot send SMS")
        }
        if (!granted(Manifest.permission.SEND_SMS)) return done("SMS permission not granted")

        val action = "com.safedrive.SMS_SENT.${System.nanoTime()}"
        val parts = try {
            smsManager().divideMessage(message)
        } catch (e: Exception) {
            return done(e.message ?: "could not prepare SMS")
        }
        val main = Handler(Looper.getMainLooper())
        var pending = parts.size
        var error: String? = null
        var finished = false

        lateinit var receiver: BroadcastReceiver
        fun finish(err: String?) {
            if (finished) return
            finished = true
            try { unregisterReceiver(receiver) } catch (_: Exception) {}
            done(err)
        }
        val timeout = Runnable { finish(error ?: "no confirmation from the network (no signal?)") }

        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (resultCode != Activity.RESULT_OK && error == null) {
                    error = when (resultCode) {
                        SmsManager.RESULT_ERROR_NO_SERVICE -> "no mobile network"
                        SmsManager.RESULT_ERROR_RADIO_OFF -> "airplane mode / radio off"
                        SmsManager.RESULT_ERROR_NULL_PDU -> "invalid message"
                        else -> "send failed (code $resultCode)"
                    }
                }
                pending--
                if (pending <= 0) {
                    main.removeCallbacks(timeout)
                    finish(error)
                }
            }
        }
        ContextCompat.registerReceiver(
            this, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED
        )

        val flags = PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
        val sent = ArrayList<PendingIntent>()
        for (i in parts.indices) {
            val intent = Intent(action).setPackage(packageName)
            sent.add(PendingIntent.getBroadcast(this, i, intent, flags))
        }
        try {
            smsManager().sendMultipartTextMessage(phone, null, parts, sent, null)
            main.postDelayed(timeout, 30_000)
        } catch (e: Exception) {
            finish(e.message ?: "send failed")
        }
    }

    /** Starts a real call (no dialer screen tap needed). */
    private fun placeCall(phone: String): String? {
        if (phone.isBlank()) return "no phone number"
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) {
            return "this device cannot place calls"
        }
        if (!granted(Manifest.permission.CALL_PHONE)) return "call permission not granted"
        return try {
            startActivity(
                Intent(Intent.ACTION_CALL, Uri.fromParts("tel", phone, null))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            null
        } catch (e: Exception) {
            e.message ?: "call failed"
        }
    }
}
