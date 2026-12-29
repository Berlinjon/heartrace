package com.berlinjon.heartrace

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.provider.OpenableColumns
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val CHANNEL = "com.berlinjon.heartrace/incoming_media"
    }

    private var methodChannel: MethodChannel? = null
    private var pendingFiles: List<String> = emptyList()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val initial = extractIncomingFiles(intent)
        if (initial.isNotEmpty()) {
            pendingFiles = initial
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getInitialIncomingFiles") {
                result.success(pendingFiles)
                pendingFiles = emptyList()
            } else {
                result.notImplemented()
            }
        }
        methodChannel = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val files = extractIncomingFiles(intent)
        if (files.isNotEmpty()) {
            val channel = methodChannel
            if (channel != null) {
                channel.invokeMethod("onIncomingFiles", files)
            } else {
                pendingFiles = files
            }
        }
    }

    private fun extractIncomingFiles(intent: Intent?): List<String> {
        if (intent == null) return emptyList()
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.let { uris.add(it) }
            Intent.ACTION_SEND -> {
                val uri = getParcelableExtraCompat(intent, Intent.EXTRA_STREAM, Uri::class.java)
                if (uri != null) uris.add(uri)
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val list = getParcelableArrayListExtraCompat(
                    intent,
                    Intent.EXTRA_STREAM,
                    Uri::class.java
                )
                if (list != null) uris.addAll(list)
            }
        }
        return uris.mapNotNull { copyUriToCache(it) }
    }

    @Suppress("DEPRECATION")
    private fun <T : Parcelable> getParcelableExtraCompat(
        intent: Intent,
        name: String,
        clazz: Class<T>
    ): T? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(name, clazz)
        } else {
            intent.getParcelableExtra(name)
        }
    }

    @Suppress("DEPRECATION")
    private fun <T : Parcelable> getParcelableArrayListExtraCompat(
        intent: Intent,
        name: String,
        clazz: Class<T>
    ): ArrayList<T>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(name, clazz)
        } else {
            intent.getParcelableArrayListExtra(name)
        }
    }

    private fun copyUriToCache(uri: Uri): String? {
        if (uri.scheme == "file") {
            return uri.path
        }
        return try {
            val fileName = resolveDisplayName(uri) ?: "shared_${System.currentTimeMillis()}"
            val sanitized = fileName.replace(Regex("""[/\\]"""), "_")
            val outDir = File(cacheDir, "incoming").apply { mkdirs() }
            val outFile = File(outDir, "${System.currentTimeMillis()}_$sanitized")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else {
                        null
                    }
                }
        } catch (_: Exception) {
            null
        }
    }
}
