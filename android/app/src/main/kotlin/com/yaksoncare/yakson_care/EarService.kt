package com.yaksoncare.yakson_care

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.AssetManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineTransducerModelConfig
import com.k2fsa.sherpa.onnx.SileroVadModelConfig
import com.k2fsa.sherpa.onnx.Vad
import com.k2fsa.sherpa.onnx.VadModelConfig
import kotlin.math.max
import kotlin.math.min

/**
 * Listens for "부기야" on the phone itself, like a phone assistant: the
 * microphone is read here, speech is found with a small voice detector and
 * turned into words with a Korean model, and only the words go to the app.
 * Nothing beeps and no sound leaves the phone. The ongoing notification
 * keeps it going with the screen off and after the app is swiped away;
 * "그만 듣기" on it turns it off.
 */
class EarService : Service() {
    private var wake: PowerManager.WakeLock? = null
    private var worker: Thread? = null
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    private var running = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        alive = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            stopSelf()
            main.post { onStoppedByPerson?.invoke() }
            return START_NOT_STICKY
        }
        val ready = EarModel.ready(this)
        try {
            val notification = notification(if (ready) null else 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(ID, notification)
            }
        } catch (error: Exception) {
            // Not allowed now (no microphone permission, or not opened from
            // the app): nothing listens.
            problem = "startForeground: $error"
            stopSelf()
            tell("off")
            return START_NOT_STICKY
        }
        if (wake == null) {
            // Short gaps would otherwise let the phone fall asleep with the
            // screen off.
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "boogi:ear").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
        if (worker?.isAlive != true) {
            running = true
            worker = Thread({ work() }, "boogi-ear").apply { start() }
        } else {
            // Already going: the app (opened again) is told where it is.
            tell(state, progress)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        alive = false
        running = false
        worker?.interrupt()
        worker = null
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        // A failure stays told, so the app can offer to try again.
        if (state != "failed") tell("off")
        super.onDestroy()
    }

    private fun work() {
        // The app closing by itself last time while the engine loaded or
        // heard (native code can end the whole app) is told, not repeated.
        val crashed = EarModel.mark(this)
        if (crashed != null) {
            EarModel.mark(this, null)
            val times = EarModel.crashes(this) + 1
            EarModel.crashes(this, times)
            problem = "crashed while $crashed ($times)"
            if (times >= 2) {
                tell("failed")
                main.post { stopSelf() }
                return
            }
        }
        if (!EarModel.ready(this)) {
            tell("fetching", 0.0)
            try {
                var shown = -1
                EarModel.fetch(this) { done ->
                    val percent = (done * 100).toInt()
                    if (percent != shown) {
                        shown = percent
                        tell("fetching", done)
                        if (percent % 5 == 0) notify(notification(percent))
                    }
                }
            } catch (error: Throwable) {
                problem = "fetch: $error"
                tell("failed")
                main.post { stopSelf() }
                return
            }
            notify(notification(null))
        }
        EarModel.mark(this, "loading")
        val engine = try {
            Engine(assets, EarModel.dir(this).path)
        } catch (error: Throwable) {
            EarModel.mark(this, null)
            problem = "engine: $error"
            tell("failed")
            main.post { stopSelf() }
            return
        }
        EarModel.mark(this, null)
        try {
            // The microphone can be lost (another app, the sound system
            // restarting): it is opened again a few times before giving up.
            var tries = 0
            while (running) {
                try {
                    listen(engine)
                } catch (error: InterruptedException) {
                    break
                } catch (error: Throwable) {
                    problem = "listen: $error"
                    if (++tries >= 5 || !running) {
                        tell("failed")
                        main.post { stopSelf() }
                        break
                    }
                    Thread.sleep(1000L * tries)
                }
            }
        } catch (_: InterruptedException) {
        } finally {
            engine.release()
        }
    }

    private fun listen(engine: Engine) {
        val minBuffer = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val record = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            max(minBuffer, RATE),
        )
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            error("no microphone")
        }
        record.startRecording()
        if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
            record.release()
            error("microphone did not start")
        }
        if (problem?.startsWith("crashed") != true) problem = null
        tell("listening")
        val chunk = ShortArray(WINDOW)
        val samples = FloatArray(WINDOW)
        // The last seconds of sound: the detector notices speech a moment
        // after it starts, so a little from before is read with it.
        val history = FloatArray(RATE * 12)
        var heard = 0L
        // Where the detector started counting; it is renewed now and then
        // so its count never runs over.
        var base = 0L
        try {
            while (running) {
                var read = 0
                while (read < WINDOW && running) {
                    val n = record.read(chunk, read, WINDOW - read)
                    // A broken microphone is opened again (above).
                    if (n < 0) error("microphone read $n")
                    if (n == 0) break
                    read += n
                }
                if (read < WINDOW) continue
                // While 부기 talks, it hears silence instead of itself.
                val quiet = muted || SystemClock.elapsedRealtime() < mutedUntil
                var loudest = 0
                for (i in 0 until WINDOW) {
                    val raw = chunk[i].toInt()
                    if (raw > loudest) loudest = raw else if (-raw > loudest) loudest = -raw
                    val sample = if (quiet) 0f else raw / 32768f
                    samples[i] = sample
                    history[((heard + i) % history.size).toInt()] = sample
                }
                heard += WINDOW
                // How loud the microphone is, for the app's check.
                level = max(loudest / 32768.0, level * 0.9)
                engine.vad.acceptWaveform(samples)
                while (!engine.vad.empty()) {
                    val segment = engine.vad.front()
                    engine.vad.pop()
                    val start = base + segment.start
                    // Never before listening began, nor further back than
                    // the last seconds kept.
                    val from = maxOf(start - BEFORE, heard - history.size + 1, 0L)
                    val to = min(heard, start + segment.samples.size + AFTER)
                    if (to - from < RATE / 5) continue
                    val sound = FloatArray((to - from).toInt()) {
                        history[((from + it) % history.size).toInt()]
                    }
                    segments++
                    EarModel.mark(this, "hearing")
                    val words = engine.hear(sound)
                    EarModel.mark(this, null)
                    lastHeard = words
                    lastHeardAt = SystemClock.elapsedRealtime()
                    if (EarModel.crashes(this) != 0) EarModel.crashes(this, 0)
                    if (words.isNotEmpty()) main.post { deliver(words) }
                }
                if (heard - base > RATE * 3600L * 12 && !engine.vad.isSpeechDetected()) {
                    engine.renewVad()
                    base = heard
                }
            }
        } finally {
            try {
                record.stop()
            } catch (_: IllegalStateException) {
            }
            record.release()
        }
    }

    private class Engine(private val assets: AssetManager, dir: String) {
        var vad = newVad()
            private set

        fun renewVad() {
            vad.release()
            vad = newVad()
        }

        private fun newVad() = Vad(
            assets,
            VadModelConfig(
                sileroVadModelConfig = SileroVadModelConfig(
                    model = "ear/silero_vad.onnx",
                    threshold = 0.5f,
                    minSilenceDuration = 0.5f,
                    minSpeechDuration = 0.2f,
                    windowSize = WINDOW,
                    maxSpeechDuration = 10f,
                ),
                sampleRate = RATE,
                numThreads = 1,
            ),
        )
        private val recognizer = OfflineRecognizer(
            null,
            OfflineRecognizerConfig(
                featConfig = FeatureConfig(RATE, 80, 0f),
                modelConfig = OfflineModelConfig(
                    transducer = OfflineTransducerModelConfig(
                        encoder = "$dir/encoder.int8.onnx",
                        decoder = "$dir/decoder.int8.onnx",
                        joiner = "$dir/joiner.int8.onnx",
                    ),
                    tokens = "$dir/tokens.txt",
                    numThreads = 2,
                    modelType = "transducer",
                    // How the "부기야" hotwords below are read. Left empty
                    // (the default here, unlike in Python), the native code
                    // exits the whole app the moment anything is heard.
                    modelingUnit = "cjkchar",
                ),
                decodingMethod = "modified_beam_search",
                maxActivePaths = 4,
                // Tried on recordings: 5 hears "부기야" said quickly without
                // taking other talk for it.
                hotwordsScore = 5.0f,
            ),
        )

        /** The words in [sound], with "부기야" made easier to hear. */
        fun hear(sound: FloatArray): String {
            val stream = recognizer.createStream(HOTWORDS)
            return try {
                stream.acceptWaveform(sound + FloatArray(RATE * 3 / 10), RATE)
                recognizer.decode(stream)
                recognizer.getResult(stream).text.trim()
            } finally {
                stream.release()
            }
        }

        fun release() {
            vad.release()
            recognizer.release()
        }
    }

    /**
     * Passes what was heard to the app; with the app closed (swiped away),
     * "부기야" opens it, the way 부기's medicine call does.
     */
    private fun deliver(words: String) {
        val app = onHeard
        if (app != null) return app(words)
        if (!EarWake.called(words)) return
        launched = words
        launchedAt = SystemClock.elapsedRealtime()
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(WAKE_CHANNEL, "부기야 대답", NotificationManager.IMPORTANCE_HIGH)
            channel.description = "앱을 닫아 둔 채 \"부기야\" 하고 부르면 부기를 열어요."
            // 부기 itself answers once it is open.
            channel.setSound(null, null)
            channel.enableVibration(false)
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
        }
        val immutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val open = PendingIntent.getActivity(
            this,
            2,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            immutable or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, WAKE_CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_ear)
            .setContentTitle("네, 부기예요!")
            .setContentText("눌러서 부기에게 말씀하세요")
            .setCategory(Notification.CATEGORY_REMINDER)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) builder.setTimeoutAfter(60000)
        try {
            manager.notify(WAKE_ID, builder.build())
        } catch (_: SecurityException) {
        }
    }

    private fun tell(state: String, progress: Double? = null) {
        Companion.state = state
        Companion.progress = progress
        main.post { onState?.invoke(state, progress) }
    }

    private fun notify(notification: Notification) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        try {
            manager.notify(ID, notification)
        } catch (_: SecurityException) {
        }
    }

    /** The ongoing notification; with [percent], while the model arrives. */
    private fun notification(percent: Int?): Notification {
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
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .addAction(action)
        if (percent == null) {
            builder.setContentTitle("부기가 듣고 있어요").setContentText("\"부기야\" 하고 부르면 대답해요")
        } else {
            builder.setContentTitle("부기가 귀를 준비하고 있어요")
                .setContentText("처음 한 번만 받아요 (약 75MB)")
                .setProgress(100, percent, false)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    companion object {
        private const val ID = 4401
        const val WAKE_ID = 4403
        private const val CHANNEL = "boogi_ear"
        private const val WAKE_CHANNEL = "boogi_wake"
        private const val RATE = 16000
        private const val WINDOW = 512
        private const val BEFORE = RATE * 4 / 10
        private const val AFTER = RATE / 5
        private const val HOTWORDS = "▁부 기 야/▁부 기 아"
        const val STOP = "com.yaksoncare.yakson_care.EAR_STOP"

        /** Set while 부기 talks, so it does not hear itself. */
        @Volatile
        var muted = false

        @Volatile
        var mutedUntil = 0L

        /** Set by [MainActivity] to pass what was heard to the app. */
        var onHeard: ((String) -> Unit)? = null

        /** "fetching" (with progress), "listening", "failed" or "off". */
        var onState: ((String, Double?) -> Unit)? = null

        /** What was heard with the app closed, for the app once it opens. */
        @Volatile
        var launched: String? = null

        @Volatile
        var launchedAt = 0L

        /** The last state told, for an app that opens while it goes on. */
        @Volatile
        var state = "off"

        @Volatile
        var progress: Double? = null

        /** Set by [MainActivity] to tell the app "그만 듣기" was pressed. */
        var onStoppedByPerson: (() -> Unit)? = null

        /** Whether the service is there now. */
        @Volatile
        var alive = false

        /** Why listening stopped or did not start, for the app's check. */
        @Volatile
        var problem: String? = null

        /** The last words made out of speech (maybe empty), and when. */
        @Volatile
        var lastHeard: String? = null

        @Volatile
        var lastHeardAt = 0L

        /** How many times speech was noticed since the app started. */
        @Volatile
        var segments = 0

        /** How loud the microphone was just now, 0..1. */
        @Volatile
        var level = 0.0
    }
}
