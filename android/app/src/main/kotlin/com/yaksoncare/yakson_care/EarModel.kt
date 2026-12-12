package com.yaksoncare.yakson_care

import android.content.Context
import android.net.ConnectivityManager
import java.io.File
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

    private val total = parts.sumOf { it.size }

    fun dir(context: Context) = File(context.filesDir, "ear-ko-2024-06-24")

    fun file(context: Context, name: String) = File(dir(context), name)

    /** Whether every part is on the phone (checked by size; the hash was checked on download). */
    fun ready(context: Context) = parts.all { file(context, it.name).length() == it.size }

    /** Whether the phone is on mobile data or another network that may cost money. */
    fun metered(context: Context): Boolean {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        return connectivity.isActiveNetworkMetered
    }

    /** Downloads what is missing; [progress] gets 0..1. Throws when it cannot. */
    fun fetch(context: Context, progress: (Double) -> Unit) {
        val dir = dir(context)
        dir.mkdirs()
        var done = parts.filter { file(context, it.name).length() == it.size }.sumOf { it.size }
        progress(done.toDouble() / total)
        for (part in parts) {
            val target = file(context, part.name)
            if (target.length() == part.size) continue
            val partial = File(dir, part.name + ".part")
            partial.delete()
            val digest = MessageDigest.getInstance("SHA-256")
            val connection = URL(BASE + part.name).openConnection() as HttpURLConnection
            connection.connectTimeout = 20000
            connection.readTimeout = 30000
            try {
                if (connection.responseCode != 200) error("HTTP ${connection.responseCode}")
                connection.inputStream.use { input ->
                    partial.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var last = 0L
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            output.write(buffer, 0, read)
                            digest.update(buffer, 0, read)
                            done += read
                            if (done - last > 512 * 1024) {
                                last = done
                                progress(done.toDouble() / total)
                            }
                        }
                    }
                }
            } finally {
                connection.disconnect()
            }
            val hash = digest.digest().joinToString("") { "%02x".format(it) }
            if (partial.length() != part.size || hash != part.sha256) {
                partial.delete()
                error("${part.name} did not arrive whole")
            }
            if (!partial.renameTo(target)) error("cannot keep ${part.name}")
        }
        progress(1.0)
    }
}
