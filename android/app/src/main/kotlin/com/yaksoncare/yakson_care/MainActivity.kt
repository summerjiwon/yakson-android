package com.yaksoncare.yakson_care

import android.Manifest
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var ear: MethodChannel? = null
    private var earAsked: MethodChannel.Result? = null
    private var earUseData = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val earChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yaksoncare/ear")
        ear = earChannel
        earChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val useData = call.argument<Boolean>("useData") ?: false
                    val granted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                        PackageManager.PERMISSION_GRANTED
                    when {
                        granted -> result.success(startEar(useData))
                        earAsked != null -> result.success("denied")
                        else -> {
                            // The microphone is asked for once, then listening
                            // starts if it was allowed.
                            earAsked = result
                            earUseData = useData
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), EAR_PERMISSION)
                        }
                    }
                }
                "stop" -> {
                    stopEar()
                    result.success(null)
                }
                "quiet" -> {
                    val quiet = call.arguments as? Boolean ?: false
                    EarService.muted = quiet
                    // A moment more after 부기 stops, for the echo of its voice.
                    if (!quiet) EarService.mutedUntil = SystemClock.elapsedRealtime() + 700
                    result.success(null)
                }
                "ready" -> result.success(EarModel.ready(this))
                "launched" -> {
                    // "부기야" heard with the app closed opened it: the app
                    // answers it now (if it was just now).
                    val words = EarService.launched
                    val fresh = SystemClock.elapsedRealtime() - EarService.launchedAt < 60000
                    EarService.launched = null
                    (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancel(EarService.WAKE_ID)
                    result.success(if (fresh) words else null)
                }
                else -> result.notImplemented()
            }
        }
        earOwner = this
        EarService.onStoppedByPerson = { ear?.invokeMethod("stopped", null) }
        EarService.onHeard = { words -> ear?.invokeMethod("heard", words) }
        EarService.onState = { state, progress ->
            ear?.invokeMethod("state", mapOf("state" to state, "progress" to progress))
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

    /**
     * Starts listening for "부기야": "started", or "wifi" when the speech
     * model still has to come and the phone is on mobile data ([useData]
     * says to use it anyway), or "off" when the phone does not allow it.
     */
    private fun startEar(useData: Boolean): String {
        if (!earSupported) return "off"
        if (!EarModel.ready(this) && !useData && EarModel.metered(this)) return "wifi"
        return try {
            val intent = Intent(this, EarService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            "started"
        } catch (_: Exception) {
            "off"
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != EAR_PERMISSION) return
        val asked = earAsked ?: return
        earAsked = null
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        asked.success(if (granted) startEar(earUseData) else "denied")
    }

    private fun stopEar() {
        stopService(Intent(this, EarService::class.java))
    }

    override fun onDestroy() {
        // Listening goes on with the app closed, like a phone assistant;
        // "부기야" then opens the app again.
        if (earOwner === this) {
            earOwner = null
            EarService.onStoppedByPerson = null
            EarService.onHeard = null
            EarService.onState = null
            // 부기 cannot be talking any more.
            EarService.muted = false
        }
        ear = null
        super.onDestroy()
    }

    private companion object {
        const val EAR_PERMISSION = 4402

        /** The activity the listening reports to, so an older one closing does not cut off a newer one. */
        var earOwner: MainActivity? = null

        /** The speech engine is built for ARM phones only. */
        val earSupported = Build.SUPPORTED_ABIS.any { it == "arm64-v8a" || it == "armeabi-v7a" }

        val phoneNumber = Regex("""\+?[0-9]{7,15}""")
    }
}
