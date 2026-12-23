package dev.milanko.dart_pdf_editor_app

import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns

/**
 * Hands Dart a reference to a granted URI, never a guessed filesystem path or a
 * writable origin. Nothing is read here: this runs on the main thread, and the
 * file can be larger than the app's Java heap.
 */
internal class IncomingPdfHandler {
    private var pending: Map<String, Any>? = null

    fun takeInitialFile(): Map<String, Any>? = pending.also { pending = null }

    fun handle(
        intent: Intent?,
        initial: Boolean,
        resolver: ContentResolver,
        deliver: (Map<String, Any>) -> Unit,
    ) {
        if (intent == null) return
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data ?: firstClipUri(intent)
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val stream = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
                stream ?: firstClipUri(intent)
            }
            else -> null
        } ?: return
        // Do not turn an externally supplied URI into a network request.
        if (uri.scheme != "content" && uri.scheme != "file") return
        // DISPLAY_NAME is optional. A provider may supply a readable file while
        // refusing metadata queries (or omit this column altogether).
        val name = try {
            if (uri.scheme == "file") uri.lastPathSegment else {
                resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { cursor ->
                        val column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (column >= 0 && cursor.moveToFirst()) cursor.getString(column) else null
                    }
            }
        } catch (_: Exception) {
            null
        }
        // Dart puts up a loading tab, then reads through the `mobile_file`
        // channel. The temporary read grant lasts as long as this activity; no
        // persistable/storage permission is required, and Dart caches the bytes
        // for recents and uses Save As.
        val payload = mapOf(
            "name" to (name?.takeIf { it.isNotBlank() } ?: "document.pdf"),
            "token" to uri.toString(),
            "provider" to (uri.authority?.takeIf { it.isNotBlank() } ?: "file"),
            // Reopened from the system's recent apps, this same intent arrives
            // again, by when the grant may be gone.
            "replayed" to
                ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0),
        )
        if (initial) pending = payload else deliver(payload)
    }

    private fun firstClipUri(intent: Intent): Uri? = intent.clipData?.let {
        if (it.itemCount > 0) it.getItemAt(0).uri else null
    }
}
