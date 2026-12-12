package com.yaksoncare.yakson_care

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var ear: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val earChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yaksoncare/ear")
        ear = earChannel
        earChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(startEar())
                "stop" -> {
                    stopEar()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EarService.onStoppedByPerson = {
            Handler(Looper.getMainLooper()).post { ear?.invokeMethod("stopped", null) }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yaksoncare/phone")
            .setMethodCallHandler { call, result ->
                if (call.method != "openDialer") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val number = call.arguments as? String
                if (number == null || (number != "119" && !number.matches(phoneNumber))) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (_: SecurityException) {
                    result.success(false)
                }
            }
    }

    /** Starts the "부기야" listening notification; false when not allowed. */
    private fun startEar(): Boolean {
        val granted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        if (!granted) return false
        return try {
            val intent = Intent(this, EarService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun stopEar() {
        stopService(Intent(this, EarService::class.java))
    }

    override fun onDestroy() {
        // The listening lives only as long as the app does.
        if (isFinishing) stopEar()
        EarService.onStoppedByPerson = null
        ear = null
        super.onDestroy()
    }

    private companion object {
        val phoneNumber = Regex("""\+?[0-9]{7,15}""")
    }
}
