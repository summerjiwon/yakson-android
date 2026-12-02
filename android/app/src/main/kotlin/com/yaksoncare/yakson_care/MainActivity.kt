package com.yaksoncare.yakson_care

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "boogi/vision")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") { result.notImplemented(); return@setMethodCallHandler }
                try {
                    val image = com.google.mlkit.vision.common.InputImage.fromFilePath(this, Uri.fromFile(java.io.File(call.arguments as String)))
                    val client = com.google.mlkit.vision.text.TextRecognition.getClient(com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions.Builder().build())
                    client.process(image).addOnSuccessListener { result.success(it.text) }
                        .addOnFailureListener { result.error("vision", "인식할 수 없어요", null) }
                        .addOnCompleteListener { client.close() }
                } catch (_: Exception) { result.error("vision", "사진을 열 수 없어요", null) }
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

    private companion object {
        val phoneNumber = Regex("""\+?[0-9]{7,15}""")
    }
}
