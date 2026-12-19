package com.airchat.app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import android.webkit.MimeTypeMap
import java.io.File
import java.util.UUID

/**
 * Where "Share → AirChat" from another app lands (see the intent filters
 * in AndroidManifest.xml). It has no UI of its own: it copies what was
 * shared into the app's cache (the read permission for the other app's
 * files only lasts while this activity runs), hands it to [SharedInbox]
 * and brings the app forward, where lib/features/share/ asks which chats
 * to send it to.
 *
 * A separate activity, so sharing never starts a second copy of the app
 * (and of its network code) inside the sharing app's task.
 */
class ShareReceiverActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val shared = intent
        Thread {
            val content = try {
                read(shared)
            } catch (e: Exception) {
                Log.w(TAG, "Reading the share failed", e)
                null
            }
            runOnUiThread {
                if (content != null) SharedInbox.put(content)
                openApp()
                finish()
            }
        }.start()
    }

    private fun openApp() {
        // Like the launcher: brings the running app forward, or starts it.
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        launch.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED,
        )
        startActivity(launch)
    }

    /** What [intent] shares: copied files and/or text. Null if nothing. */
    private fun read(intent: Intent): Map<String, Any>? {
        val uris = mutableListOf<Uri>()
        when (intent.action) {
            Intent.ACTION_SEND -> streamExtra(intent)?.let { uris.add(it) }
            Intent.ACTION_SEND_MULTIPLE -> uris.addAll(streamListExtra(intent))
            else -> return null
        }
        val text = listOfNotNull(
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim(),
        ).firstOrNull { it.isNotEmpty() }

        val dir = File(cacheDir, "shared/${UUID.randomUUID()}")
        val files = mutableListOf<String>()
        failure = null
        for (uri in uris.take(MAX_FILES)) {
            copy(uri, dir)?.let { files.add(it.absolutePath) }
        }
        if (files.isEmpty() && text == null) {
            dir.deleteRecursively()
            // Tell the user why nothing came through.
            return failure?.let { mapOf("error" to it) }
        }
        val content = mutableMapOf<String, Any>("files" to files)
        if (files.isNotEmpty()) content["dir"] = dir.absolutePath
        text?.let { content["text"] = it.take(MAX_TEXT) }
        return content
    }

    /** Why the last item couldn't be read, in a few words. */
    private var failure: String? = null

    /**
     * Copies [uri] into [dir] under its display name; null if it can't be
     * read. One unreadable item never drops the rest of the share.
     */
    private fun copy(uri: Uri, dir: File): File? {
        // Only content shared by another app, never this app's own files
        // (a file:// URI could point anywhere).
        if (uri.scheme != "content" || uri.authority?.startsWith(packageName) == true) {
            failure = "unsupported file"
            return null
        }
        var target: File? = null
        try {
            dir.mkdirs()
            val out = uniqueFile(dir, safeName(uri))
            target = out
            val input = contentResolver.openInputStream(uri)
            if (input == null) {
                out.delete()
                failure = "file not found"
                return null
            }
            input.use { src -> out.outputStream().use { dst -> src.copyTo(dst) } }
            return out
        } catch (e: Exception) {
            Log.w(TAG, "Could not read a shared item from ${uri.authority}", e)
            failure = when (e) {
                is SecurityException -> "permission denied"
                is java.io.FileNotFoundException -> "file not found"
                else -> "couldn't read it"
            }
            target?.delete()
            return null
        }
    }

    /** The shared file's name, without folders, with an extension. */
    private fun safeName(uri: Uri): String {
        // Some providers refuse queries; then the link's last part will do.
        var name = try {
            contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
        } catch (e: Exception) {
            null
        } ?: uri.lastPathSegment
        name = name?.substringAfterLast('/')?.substringAfterLast('\\')
            ?.replace(Regex("[\\u0000-\\u001f]"), "")?.trim()
        if (name.isNullOrEmpty() || name == "." || name == "..") name = "Shared file"
        if (!name.contains('.')) {
            val ext = (try { contentResolver.getType(uri) } catch (e: Exception) { null })
                ?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
            if (ext != null) name = "$name.$ext"
        }
        return name.take(120)
    }

    private fun uniqueFile(dir: File, name: String): File {
        var file = File(dir, name)
        val base = name.substringBeforeLast('.', name)
        val ext = if (name.contains('.')) "." + name.substringAfterLast('.') else ""
        var n = 2
        while (file.exists()) file = File(dir, "$base ($n)$ext").also { n++ }
        return file
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri> =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
        }) ?: emptyList()

    companion object {
        private const val TAG = "AirChatShare"

        /** At most this many files from one share. */
        const val MAX_FILES = 100

        /** Shared text is cut to this many characters. */
        const val MAX_TEXT = 65536
    }
}

/**
 * Shares waiting for the Flutter side, in this process. Every share is
 * queued; while the engine runs, [MainActivity] nudges the Dart side,
 * which collects them with `takePending` (it also does once at start), so
 * none is lost if Dart isn't listening yet.
 */
object SharedInbox {
    private val pending = mutableListOf<Map<String, Any>>()
    var listener: (() -> Unit)? = null

    fun put(content: Map<String, Any>) {
        synchronized(pending) { pending.add(content) }
        listener?.invoke()
    }

    fun take(): List<Map<String, Any>> = synchronized(pending) {
        val all = pending.toList()
        pending.clear()
        all
    }
}
