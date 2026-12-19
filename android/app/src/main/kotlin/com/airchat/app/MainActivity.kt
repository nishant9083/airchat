package com.airchat.app

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * Hosts the Flutter UI. Networking is all Dart (lib/transport). Small
 * platform channels: video thumbnails (lib/shared/media/video_thumbnails.dart),
 * telling the gallery about received media
 * (lib/core/storage/media_library.dart), picture-in-picture for video
 * calls (lib/features/calls/picture_in_picture.dart), and content shared
 * to AirChat from other apps (ShareReceiverActivity,
 * lib/features/share/share_inbox.dart), and Back on the home screen sending
 * the app to the background (lib/app/android/background.dart).
 */
class MainActivity : FlutterActivity() {
    private var pipChannel: MethodChannel? = null

    /** True while the video call screen is open: leaving the app enters PiP. */
    private var pipAllowed = false

    private val pipSupported: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val share = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "airchat/share",
        )
        share.setMethodCallHandler { call, result ->
            if (call.method == "takePending") {
                result.success(SharedInbox.take())
            } else {
                result.notImplemented()
            }
        }
        SharedInbox.listener = {
            Handler(Looper.getMainLooper()).post { share.invokeMethod("available", null) }
        }
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "airchat/pip",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAllowed" -> {
                        pipAllowed = call.argument<Boolean>("allowed") == true
                        updatePipParams()
                        result.success(pipSupported)
                    }
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "airchat/app",
        ).setMethodCallHandler { call, result ->
            if (call.method == "moveToBack") {
                // Like the Home button: the app keeps running (and stays
                // reachable) instead of closing.
                result.success(moveTaskToBack(true))
            } else {
                result.notImplemented()
            }
        }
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

    // -------------------------------------------------------------------
    // Picture-in-picture for video calls
    // -------------------------------------------------------------------

    private fun pipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val builder = PictureInPictureParams.Builder()
            // Portrait, like a phone's camera picture.
            .setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: the system enters PiP itself, with a smooth
            // animation, when the user leaves the app.
            builder.setAutoEnterEnabled(pipAllowed)
            builder.setSeamlessResizeEnabled(false)
        }
        return builder.build()
    }

    private fun updatePipParams() {
        if (!pipSupported) return
        pipParams()?.let { setPictureInPictureParams(it) }
    }

    private fun enterPip(): Boolean {
        if (!pipSupported || !pipAllowed) return false
        val params = pipParams() ?: return false
        return try {
            enterPictureInPictureMode(params)
        } catch (e: IllegalStateException) {
            false
        }
    }

    /** Android 8–11: Home or recents during a video call enters PiP. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipAllowed && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterPip()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("changed", isInPictureInPictureMode)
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        SharedInbox.listener = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
