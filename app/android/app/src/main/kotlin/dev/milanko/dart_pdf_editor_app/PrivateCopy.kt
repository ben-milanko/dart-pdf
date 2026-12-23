package dev.milanko.dart_pdf_editor_app

import android.content.ContentResolver
import android.net.Uri
import android.system.ErrnoException
import android.system.OsConstants
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.util.UUID

/// Copies a granted URI into the app's cache a small buffer at a time, so a PDF
/// of any size can be read whole without ever sitting in the Java heap. That
/// heap has a small per-app limit (128 MB on some tablets), and reading a large
/// file into it ends the process with an OutOfMemoryError.
///
/// Dart reads the copy with `dart:io` and deletes it. A copy left behind by a
/// process that died in between is cleared the next time one is made.
internal class PrivateCopy(cacheDir: File) {
    private val dir = File(cacheDir, "opening")
    private var cleared = false

    /// Call off the main thread: a cloud provider may download the whole file.
    @Synchronized
    fun of(uri: Uri, resolver: ContentResolver): File {
        if (!cleared) {
            dir.deleteRecursively()
            cleared = true
        }
        dir.mkdirs()
        val copy = File(dir, "${UUID.randomUUID()}.pdf")
        try {
            val input = resolver.openInputStream(uri)
                ?: throw FileNotFoundException("The provider returned no data")
            input.use { from ->
                copy.outputStream().use { to -> from.copyTo(to, bufferBytes) }
            }
            return copy
        } catch (e: Exception) {
            copy.delete()
            throw e
        }
    }

    companion object {
        private const val bufferBytes = 256 * 1024

        /// The channel error code Dart turns into a message for the user.
        fun errorCode(e: Exception): String {
            val errno = generateSequence<Throwable>(e) { it.cause }
                .filterIsInstance<ErrnoException>().firstOrNull()?.errno
            val full = errno == OsConstants.ENOSPC || errno == OsConstants.EDQUOT
            return if (e is IOException && full) "no_space" else "read_failed"
        }
    }
}
