package com.yaksoncare.yakson_care

import android.content.Context
import android.net.ConnectivityManager
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * The Korean speech model 부기 listens with. It is too big for the app
 * itself (about 75MB), so it is downloaded once from the app's GitHub
 * repository and checked before it is used.
 */
object EarModel {
    private const val BASE =
        "https://raw.githubusercontent.com/summerjiwon/yakson-android/ear-model/"

    class Part(val name: String, val size: Long, val sha256: String)

    val parts = listOf(
        Part("tokens.txt", 60246, "016bdf0965029263b7ad01b742366ee542ef0bef38261510e8176ff6f2e9e668"),
        Part("decoder.int8.onnx", 2844692, "2cc8c04ea080a657c18ebc59702e6b049cef08163eba5d68ac5bf707925cb0fb"),
        Part("joiner.int8.onnx", 2581421, "eb654db1ea2cc9d63474855f65958b6059084692a9f2eb4f3812aceb1e416a20"),
        Part("encoder.int8.onnx", 70784728, "8b196d723421a0513c98ec25da2c43420c029e817f5e4a90b29ff80291c0af2b"),
    )

    val total = parts.sumOf { it.size }

    /** How much of the model is on the phone, finished or not. */
    fun have(context: Context): Long = parts.sumOf { part ->
        val file = file(context, part.name)
        if (file.length() == part.size) part.size else File(dir(context), part.name + ".part").length()
    }

    fun dir(context: Context) = File(context.filesDir, "ear-ko-2024-06-24")

    fun file(context: Context, name: String) = File(dir(context), name)

    /** Whether every part is on the phone (checked by size; the hash was checked on download). */
    fun ready(context: Context) = parts.all { file(context, it.name).length() == it.size }

    /** Whether the phone is on mobile data or another network that may cost money. */
    fun metered(context: Context): Boolean = try {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        connectivity.isActiveNetworkMetered
    } catch (_: Exception) {
        // Not known (the permission to ask was missing before 0.3.1): the
        // person is asked rather than data used.
        true
    }

    /**
     * Downloads what is missing; [progress] gets 0..1. A dropped connection
     * is retried and goes on from where it stopped. Throws when it cannot.
     */
    fun fetch(context: Context, progress: (Double) -> Unit) {
        val dir = dir(context)
        dir.mkdirs()
        var done = parts.filter { file(context, it.name).length() == it.size }.sumOf { it.size }
        progress(done.toDouble() / total)
        for (part in parts) {
            val target = file(context, part.name)
            if (target.length() == part.size) continue
            val partial = File(dir, part.name + ".part")
            if (partial.length() > part.size) partial.delete()
            var tries = 0
            while (partial.length() < part.size) {
                try {
                    download(part, partial) { have -> progress((done + have).toDouble() / total) }
                } catch (error: IOException) {
                    if (Thread.currentThread().isInterrupted || ++tries >= 6) throw error
                    Thread.sleep(2000L * tries)
                    continue
                }
                if (partial.length() < part.size && ++tries >= 6) {
                    throw IOException("${part.name} keeps stopping early")
                }
            }
            if (sha256(partial) != part.sha256) {
                partial.delete()
                error("${part.name} did not arrive whole")
            }
            if (!partial.renameTo(target)) error("cannot keep ${part.name}")
            done += part.size
        }
        progress(1.0)
    }

    /** Adds to [partial] what is still missing of [part]. */
    private fun download(part: Part, partial: File, progress: (Long) -> Unit) {
        val have = partial.length()
        val connection = URL(BASE + part.name).openConnection() as HttpURLConnection
        connection.connectTimeout = 20000
        connection.readTimeout = 30000
        if (have > 0) connection.setRequestProperty("Range", "bytes=$have-")
        try {
            val append = when (val code = connection.responseCode) {
                206 -> true
                200 -> false
                else -> throw IOException("HTTP $code")
            }
            connection.inputStream.use { input ->
                FileOutputStream(partial, append).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var got = if (append) have else 0L
                    var shown = got
                    while (got < part.size) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        output.write(buffer, 0, read)
                        got += read
                        if (got - shown > 512 * 1024) {
                            shown = got
                            progress(got)
                        }
                    }
                }
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun stage(context: Context) = File(context.filesDir, "ear-stage")

    private fun crashFile(context: Context) = File(context.filesDir, "ear-crashes")

    /**
     * The step the speech engine is in while a crash in it would end the
     * whole app (loading, hearing), kept on disk so the next start knows.
     */
    fun mark(context: Context): String? =
        stage(context).takeIf { it.exists() }?.let { runCatching { it.readText() }.getOrNull() ?: "?" }

    fun mark(context: Context, step: String?) {
        runCatching { if (step == null) stage(context).delete() else stage(context).writeText(step) }
    }

    /** How many times in a row the engine ended the app. */
    fun crashes(context: Context): Int =
        runCatching { crashFile(context).readText().trim().toInt() }.getOrDefault(0)

    fun crashes(context: Context, times: Int) {
        runCatching { if (times == 0) crashFile(context).delete() else crashFile(context).writeText("$times") }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(256 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
