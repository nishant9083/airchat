package com.airchat.app

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * Hosts the Flutter UI. Networking is all Dart (lib/transport). Two small
 * platform channels: video thumbnails (lib/shared/media/video_thumbnails.dart)
 * and telling the gallery about received media
 * (lib/core/storage/media_library.dart).
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "airchat/media",
        ).setMethodCallHandler { call, result ->
            if (call.method != "scan") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val paths = call.argument<List<String>>("paths").orEmpty()
            // Adds the files to the gallery at once (new media, or all of
            // it when the user turns the gallery back on). Runs in the
            // background.
            if (paths.isNotEmpty()) {
                MediaScannerConnection.scanFile(
                    applicationContext,
                    paths.toTypedArray(),
                    null,
                    null,
                )
            }
            result.success(null)
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "airchat/video_thumbnail",
        ).setMethodCallHandler { call, result ->
            if (call.method != "make") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val out = call.argument<String>("out")
            val maxSize = call.argument<Int>("maxSize") ?: 480
            if (path == null || out == null) {
                result.error("args", "path and out are required", null)
                return@setMethodCallHandler
            }
            val main = Handler(Looper.getMainLooper())
            // Decoding a frame takes tens of milliseconds: off the UI thread.
            Thread {
                val reply = try {
                    makeThumbnail(path, out, maxSize)
                } catch (e: Exception) {
                    main.post { result.error("thumbnail", e.message, null) }
                    return@Thread
                }
                main.post { result.success(reply) }
            }.start()
        }
    }

    /**
     * Writes a JPEG of a representative frame of [path] to [out], at most
     * [maxSize] on its longer side. Returns the length in milliseconds
     * (or null if unknown), or throws if no frame could be read.
     */
    private fun makeThumbnail(path: String, out: String, maxSize: Int): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
            val width = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull() ?: 0
            val height = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull() ?: 0
            // A frame a little in, not the very first: those are often black.
            val atUs = ((durationMs ?: 0L) * 1000L / 10L).coerceAtMost(1_000_000L)
            val frame: Bitmap = if (Build.VERSION.SDK_INT >= 27 && width > 0 && height > 0) {
                val scale = minOf(1f, maxSize.toFloat() / maxOf(width, height))
                retriever.getScaledFrameAtTime(
                    atUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    (width * scale).toInt().coerceAtLeast(1),
                    (height * scale).toInt().coerceAtLeast(1),
                )
            } else {
                retriever.getFrameAtTime(atUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } ?: throw IllegalStateException("no frame in $path")
            File(out).parentFile?.mkdirs()
            FileOutputStream(out).use { frame.compress(Bitmap.CompressFormat.JPEG, 80, it) }
            frame.recycle()
            return mapOf("durationMs" to durationMs)
        } finally {
            retriever.release()
        }
    }
}
