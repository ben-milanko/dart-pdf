package dev.milanko.dart_pdf_editor_app

import org.junit.Assert.*
import org.junit.Test
import java.io.File

class CrashHandlerTest {
    @Test fun onlyRootClassAndFramesReachDiskAndTheOriginalExceptionIsForwarded() {
        val file = File.createTempFile("crash-handler", ".txt")
        try {
            val thread = Thread("private-thread")
            val root = IllegalStateException("/home/example/document.pdf")
            root.stackTrace = arrayOf(
                StackTraceElement("test.Reader", "open", "document.pdf", 42),
                StackTraceElement("test.Bad", "private text", "name", 1),
                StackTraceElement("test.Native", "call", "name", -2)
            )
            val error = RuntimeException("private message", root)
            var calls = 0
            val handler = CrashHandler(file) { actualThread, actualError ->
                assertSame(thread, actualThread)
                assertSame(error, actualError)
                calls++
            }
            handler.uncaughtException(thread, error)
            assertEquals("java.lang.IllegalStateException\ntest.Reader.open:42", file.readText())
            assertEquals(1, calls)
            CrashHandler(file.parentFile!!) { _, _ -> calls++ }.uncaughtException(thread, error)
            assertEquals(2, calls)
        } finally {
            file.delete()
        }
    }
}
