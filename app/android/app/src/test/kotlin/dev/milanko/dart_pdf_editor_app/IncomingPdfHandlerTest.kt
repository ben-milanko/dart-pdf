package dev.milanko.dart_pdf_editor_app

import android.content.*
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File
import java.io.IOException

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class IncomingPdfHandlerTest {
    private val context get() = RuntimeEnvironment.getApplication()
    private val uri = Uri.parse("content://pdf-fixture/opaque/42")
    private val bytes = "%PDF-1.7\nsynthetic incoming transport fixture\n%%EOF".toByteArray()
    private lateinit var provider: FixtureProvider

    @Before fun setup() {
        provider = Robolectric.buildContentProvider(FixtureProvider::class.java)
            .create("pdf-fixture").get()
        provider.file = File(context.cacheDir, "fixture.pdf").apply { writeBytes(bytes) }
    }

    private fun view(data: Uri? = uri) = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(data, "application/pdf")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }

    @Test fun pdfResolverAcceptsTypeOnlyContentAndFileButNotOtherTypesOrNetwork() {
        val pm = context.packageManager
        fun matches(intent: Intent) = pm.queryIntentActivities(intent,
            PackageManager.MATCH_DEFAULT_ONLY).any {
            it.activityInfo.name == "dev.milanko.dart_pdf_editor_app.MainActivity"
        }
        assertTrue(matches(view(null)))
        assertTrue(matches(view()))
        assertTrue(matches(view(Uri.parse("file:///storage/Download/test.pdf"))))
        assertFalse(matches(view(Uri.parse("https://example.invalid/test.pdf"))))
        assertFalse(matches(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "image/png")))
        assertTrue(matches(Intent(Intent.ACTION_SEND).setType("application/pdf")))
    }

    @Test fun coldOpenIsDrainedOnceAndWarmOpenDeliversAReadOnlyReference() {
        val handler = IncomingPdfHandler()
        val delivered = mutableListOf<Map<String, Any>>()
        handler.handle(view(), true, context.contentResolver, delivered::add)
        assertTrue(delivered.isEmpty())
        val initial = handler.takeInitialFile()!!
        assertEquals(uri.toString(), initial["token"])
        assertEquals("fixture.pdf", initial["name"])
        assertEquals("pdf-fixture", initial["provider"])
        assertEquals(false, initial["replayed"])
        assertFalse(initial.containsKey("path"))
        assertNull(handler.takeInitialFile())
        handler.handle(view(), false, context.contentResolver, delivered::add)
        assertEquals(uri.toString(), delivered.single()["token"])
        assertNull(handler.takeInitialFile())
    }

    @Test fun handlingAnIntentNeverReadsTheFile() {
        // It runs on the main thread, and the file may not fit in the heap.
        val handler = IncomingPdfHandler()
        handler.handle(view(), true, context.contentResolver) { fail("cold open") }
        assertEquals(0, provider.opens)
        assertFalse(handler.takeInitialFile()!!.containsKey("bytes"))
    }

    @Test fun relaunchFromRecentAppsIsMarkedReplayed() {
        val handler = IncomingPdfHandler()
        val intent = view().addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY)
        handler.handle(intent, true, context.contentResolver) { fail("cold open") }
        assertEquals(true, handler.takeInitialFile()!!["replayed"])
    }

    @Test fun sendSupportsExtraStreamAndClipDataOnly() {
        for (useClip in listOf(false, true)) {
            val intent = Intent(Intent.ACTION_SEND).setType("application/pdf")
            if (useClip) intent.clipData = ClipData.newRawUri("PDF", uri)
            else intent.putExtra(Intent.EXTRA_STREAM, uri)
            val handler = IncomingPdfHandler()
            handler.handle(intent, true, context.contentResolver) { fail("cold open") }
            assertEquals(uri.toString(), handler.takeInitialFile()!!["token"])
        }
    }

    @Test fun optionalMetadataCannotDiscardReadablePdf() {
        for (mode in listOf("throws", "missing", "empty")) {
            provider.metadata = mode
            val handler = IncomingPdfHandler()
            handler.handle(view(), true, context.contentResolver) { fail("cold open") }
            val result = handler.takeInitialFile()!!
            assertEquals("document.pdf", result["name"])
            assertEquals(uri.toString(), result["token"])
        }
    }

    @Test fun unrelatedIntentsDoNotDeliver() {
        val handler = IncomingPdfHandler()
        handler.handle(Intent(Intent.ACTION_MAIN).setData(uri), false,
            context.contentResolver) { fail("launcher") }
        handler.handle(view(Uri.parse("https://example.invalid/test.pdf")), false,
            context.contentResolver) { fail("network") }
        handler.handle(view(null), false, context.contentResolver) { fail("no URI") }
    }

    @Test fun privateCopyReadsContentAndFileUris() {
        for (source in listOf(uri, Uri.fromFile(provider.file))) {
            val copy = PrivateCopy(context.cacheDir).of(source, context.contentResolver)
            assertArrayEquals(bytes, copy.readBytes())
            assertEquals(File(context.cacheDir, "opening"), copy.parentFile)
        }
    }

    @Test fun privateCopyReadsAProviderThatOnlyStreams() {
        provider.pipe = true
        val copy = PrivateCopy(context.cacheDir).of(uri, context.contentResolver)
        assertArrayEquals(bytes, copy.readBytes())
    }

    @Test fun deniedReadReportsAndLeavesNothingBehind() {
        provider.deny = true
        try {
            PrivateCopy(context.cacheDir).of(uri, context.contentResolver)
            fail("denied")
        } catch (e: SecurityException) {
            assertEquals("read_failed", PrivateCopy.errorCode(e))
        }
        assertEquals(0, File(context.cacheDir, "opening").list()!!.size)
    }

    @Test fun firstCopyClearsLeftoversAndLaterOnesKeepEachOther() {
        val leftover = File(context.cacheDir, "opening/old.pdf")
        leftover.parentFile!!.mkdirs()
        leftover.writeBytes(bytes)
        val copies = PrivateCopy(context.cacheDir)
        val first = copies.of(uri, context.contentResolver)
        val second = copies.of(uri, context.contentResolver)
        assertFalse(leftover.exists())
        assertTrue(first.exists() && second.exists())
    }

    @Test fun fullStorageHasItsOwnErrorCode() {
        val full = IOException("write failed",
            ErrnoException("write", OsConstants.ENOSPC))
        assertEquals("no_space", PrivateCopy.errorCode(full))
        assertEquals("read_failed", PrivateCopy.errorCode(IOException("offline")))
    }
}

class FixtureProvider : ContentProvider() {
    lateinit var file: File
    var metadata = "name"
    var deny = false
    var pipe = false
    var opens = 0
    override fun onCreate() = true
    override fun getType(uri: Uri) = "application/pdf"
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        opens++
        if (deny) throw SecurityException("Synthetic denied grant")
        check(mode == "r")
        if (pipe) {
            val (read, write) = ParcelFileDescriptor.createPipe()
            ParcelFileDescriptor.AutoCloseOutputStream(write).use { it.write(file.readBytes()) }
            return read
        }
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    }
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
        selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        if (metadata == "throws") throw SecurityException("Metadata unavailable")
        if (metadata == "missing") return MatrixCursor(arrayOf("other"))
        return MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME)).apply {
            if (metadata != "empty") addRow(arrayOf("fixture.pdf"))
        }
    }
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<out String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?,
        args: Array<out String>?) = 0
}
