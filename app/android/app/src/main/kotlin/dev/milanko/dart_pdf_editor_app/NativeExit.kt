package dev.milanko.dart_pdf_editor_app

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.ByteArrayOutputStream

/** API 31 is the first release with a native debuggerd trace stream. */
internal fun nativeExit(context: Context, since: Long, until: Long): ByteArray? {
    if (Build.VERSION.SDK_INT < 31 || since <= 0 || since >= until) return null
    return try {
        val manager = context.getSystemService(ActivityManager::class.java) ?: return null
        val crash = manager.getHistoricalProcessExitReasons(null, 0, 32).firstOrNull {
            it.reason == ApplicationExitInfo.REASON_CRASH_NATIVE &&
                it.timestamp >= since && it.timestamp < until
        } ?: return null
        crash.traceInputStream?.use { stream ->
            val bytes = ByteArrayOutputStream()
            val chunk = ByteArray(8192)
            while (true) {
                val read = stream.read(chunk)
                if (read < 0) break
                if (read == 0 || bytes.size() + read > 4 * 1024 * 1024) return null
                bytes.write(chunk, 0, read)
            }
            bytes.toByteArray()
        }
    } catch (_: Exception) {
        null
    }
}
