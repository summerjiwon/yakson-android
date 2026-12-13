package com.yaksoncare.yakson_care

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var ear: MethodChannel? = null
    private var earAsked: MethodChannel.Result? = null
    private var earUseData = false
    private var setupAsked: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val earChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yaksoncare/ear")
        ear = earChannel
        earChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val useData = call.argument<Boolean>("useData") ?: false
                    // Asked again by the person: crashes before are let go.
                    if (call.argument<Boolean>("retry") == true) EarModel.crashes(this, 0)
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
                "check" -> result.success(
                    try {
                        check()
                    } catch (error: Exception) {
                        mapOf("problem" to "check: $error")
                    },
                )
                "settings" -> {
                    // The app's notification settings, else its own page.
                    val page = if (call.arguments == "notifications" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                    }
                    result.success(
                        try {
                            startActivity(page)
                            true
                        } catch (_: Exception) {
                            false
                        },
                    )
                }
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yaksoncare/setup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "state" -> result.success(setupState())
                    "basics" -> {
                        val wanted = buildList {
                            add(Manifest.permission.RECORD_AUDIO)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                add(Manifest.permission.POST_NOTIFICATIONS)
                            }
                        }.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
                        if (wanted.isEmpty() || setupAsked != null || earAsked != null) {
                            result.success(true)
                        } else {
                            setupAsked = result
                            requestPermissions(wanted.toTypedArray(), SETUP_PERMISSION)
                        }
                    }
                    "battery" -> result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                            open(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri())),
                    )
                    "exactAlarms" -> result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            open(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, packageUri())),
                    )
                    "fullScreen" -> result.success(
                        Build.VERSION.SDK_INT >= 34 &&
                            open(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, packageUri())),
                    )
                    else -> result.notImplemented()
                }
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

    private fun packageUri() = Uri.fromParts("package", packageName, null)

    private fun open(page: Intent): Boolean = try {
        startActivity(page)
        true
    } catch (_: Exception) {
        false
    }

    /** What the phone allows 부기 now, for the "부기 준비하기" setup. */
    private fun setupState(): Map<String, Boolean> {
        val notifications = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val alarms = getSystemService(ALARM_SERVICE) as AlarmManager
        val power = getSystemService(POWER_SERVICE) as PowerManager
        return mapOf(
            "mic" to (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED),
            "notifications" to notifications.areNotificationsEnabled(),
            "exactAlarms" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()),
            "fullScreen" to (Build.VERSION.SDK_INT < 34 || notifications.canUseFullScreenIntent()),
            "battery" to power.isIgnoringBatteryOptimizations(packageName),
        )
    }

    /** Where "부기야" listening is, for the app's check screen. */
    private fun check(): Map<String, Any?> {
        val notifications = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        val channel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.getNotificationChannel("boogi_ear")?.importance
        } else {
            null
        }
        val power = getSystemService(POWER_SERVICE) as PowerManager
        val heardAt = EarService.lastHeardAt
        return mapOf(
            "phone" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "android" to Build.VERSION.SDK_INT,
            "abi" to Build.SUPPORTED_ABIS.firstOrNull(),
            "supported" to earSupported,
            "mic" to (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED),
            "notifications" to notifications.areNotificationsEnabled(),
            "channelOff" to (channel == NotificationManager.IMPORTANCE_NONE),
            "model" to EarModel.ready(this),
            "modelBytes" to EarModel.have(this),
            "modelTotal" to EarModel.total,
            "running" to EarService.alive,
            "state" to EarService.state,
            "progress" to EarService.progress,
            "problem" to EarService.problem,
            "crashes" to EarModel.crashes(this),
            "heard" to EarService.lastHeard,
            "heardAgo" to if (heardAt == 0L) null else (SystemClock.elapsedRealtime() - heardAt) / 1000,
            "segments" to EarService.segments,
            "level" to EarService.level,
            "muted" to (EarService.muted || SystemClock.elapsedRealtime() < EarService.mutedUntil),
            "battery" to power.isIgnoringBatteryOptimizations(packageName),
            "metered" to EarModel.metered(this),
        )
    }

    /**
     * Starts listening for "부기야": "started", or "wifi" when the speech
     * model still has to come and the phone is on mobile data ([useData]
     * says to use it anyway), or "off" when the phone does not allow it.
     */
    private fun startEar(useData: Boolean): String {
        if (!earSupported) {
            EarService.problem = "abi ${Build.SUPPORTED_ABIS.joinToString()}"
            return "off"
        }
        return try {
            if (!EarModel.ready(this) && !useData && EarModel.metered(this)) return "wifi"
            val intent = Intent(this, EarService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            "started"
        } catch (error: Exception) {
            EarService.problem = "start: $error"
            "off"
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SETUP_PERMISSION) {
            setupAsked?.success(true)
            setupAsked = null
            return
        }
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
        const val SETUP_PERMISSION = 4405

        /** The activity the listening reports to, so an older one closing does not cut off a newer one. */
        var earOwner: MainActivity? = null

        /** The speech engine is built for ARM phones only. */
        val earSupported = Build.SUPPORTED_ABIS.any { it == "arm64-v8a" || it == "armeabi-v7a" }

        val phoneNumber = Regex("""\+?[0-9]{7,15}""")
    }
}
