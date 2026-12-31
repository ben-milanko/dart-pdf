package dev.milanko.dart_pdf_editor_app

import java.io.File

/** Never call Throwable.toString(), printStackTrace() or StackTraceElement.toString(). */
internal class CrashHandler(
    private val file: File,
    private val previous: Thread.UncaughtExceptionHandler
) : Thread.UncaughtExceptionHandler {
    override fun uncaughtException(thread: Thread, error: Throwable) {
        try {
            var root = error
            // Limit pathological cause chains, including cycles.
            for (i in 0 until 64) {
                root = root.cause ?: break
            }
            val name = root.javaClass.name
            if (!exception.matches(name)) return
            val text = StringBuilder(name)
            var count = 0
            for (element in root.stackTrace) {
                val frame = "${element.className}.${element.methodName}:${element.lineNumber}"
                if (!location.matches(frame)) continue
                if (text.length + frame.length + 1 > 3800) break
                text.append('\n').append(frame)
                if (++count == 32) break
            }
            if (count > 0) file.writeText(text.toString(), Charsets.US_ASCII)
        } catch (_: Throwable) {
            // A failed note must never interfere with Android's crash handling.
        } finally {
            previous.uncaughtException(thread, error)
        }
    }

    companion object {
        private val exception = Regex("""([a-z][a-z0-9_]{0,30}\.){1,8}[A-Z][A-Za-z0-9]{0,60}(Exception|Error)""")
        private val location = Regex("""[A-Za-z0-9_$.<>]{3,120}:[0-9]{1,6}""")

        fun install(file: File) {
            val previous = Thread.getDefaultUncaughtExceptionHandler() ?: return
            if (previous !is CrashHandler) {
                Thread.setDefaultUncaughtExceptionHandler(CrashHandler(file, previous))
            }
        }
    }
}
