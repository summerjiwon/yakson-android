package com.yaksoncare.yakson_care

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps the app's microphone while it is in the background, so "부기야"
 * listening goes on with the screen off or in another app. The ongoing
 * notification says so, and "그만 듣기" on it turns listening off.
 */
class EarService : Service() {
    private var wake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            stopSelf()
            onStoppedByPerson?.invoke()
            return START_NOT_STICKY
        }
        try {
            val notification = notification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(ID, notification)
            }
        } catch (_: Exception) {
            // Not allowed now (no microphone permission, or started from the
            // background): listening stays on the home screen only.
            stopSelf()
            onStoppedByPerson?.invoke()
            return START_NOT_STICKY
        }
        if (wake == null) {
            // Short gaps between listening turns would otherwise let the
            // phone fall asleep with the screen off.
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "boogi:ear").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
        running = true
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiping the app away ends the listening with it.
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        super.onDestroy()
    }

    private fun notification(): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL, "부기야 듣기", NotificationManager.IMPORTANCE_LOW)
            channel.description = "부기가 \"부기야\"를 듣고 있을 때 알림 줄에 보여요."
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }
        val immutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            immutable or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stop = PendingIntent.getService(
            this,
            1,
            Intent(this, EarService::class.java).setAction(STOP),
            immutable or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        @Suppress("DEPRECATION")
        val action = Notification.Action.Builder(0, "그만 듣기", stop).build()
        builder
            .setSmallIcon(R.drawable.ic_stat_ear)
            .setContentTitle("부기가 듣고 있어요")
            .setContentText("\"부기야\" 하고 부르면 대답해요")
            .setContentIntent(open)
            .setOngoing(true)
            .setShowWhen(false)
            .addAction(action)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    companion object {
        private const val ID = 4401
        private const val CHANNEL = "boogi_ear"
        const val STOP = "com.yaksoncare.yakson_care.EAR_STOP"

        @Volatile
        var running = false

        /** Set by [MainActivity] to tell the app "그만 듣기" was pressed. */
        var onStoppedByPerson: (() -> Unit)? = null
    }
}
