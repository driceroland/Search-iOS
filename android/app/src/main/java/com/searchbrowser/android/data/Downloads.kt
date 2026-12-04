package com.searchbrowser.android.data

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.CookieManager
import android.webkit.URLUtil
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.design.Feel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

sealed class DownloadShown {
    data object Going : DownloadShown()
    data class Done(val uri: Uri, val fileName: String, val mimeType: String) : DownloadShown()
    data object Failed : DownloadShown()
}

/**
 * In-app coroutine downloader saving directly to Android Downloads (MediaStore on Q+),
 * driving the floating circular progress button matching Downloads.swift.
 */
object Downloads {
    var shown by mutableStateOf<DownloadShown?>(null)
        private set

    var progress by mutableFloatStateOf(0f)
        private set

    private var activeJob: Job? = null
    private var hideJob: Job? = null

    fun start(
        context: Context,
        url: String,
        userAgent: String?,
        contentDisposition: String?,
        mimeType: String?,
        onFailed: (String) -> Unit,
    ) {
        val fileName = URLUtil.guessFileName(url, contentDisposition, mimeType).ifBlank { "Download" }
        val resolvedMime = mimeType?.takeIf { it.isNotBlank() } ?: "application/octet-stream"
        Feel.tick()
        hideJob?.cancel()
        progress = 0.04f
        shown = DownloadShown.Going

        activeJob?.cancel()
        activeJob = Store.ioScope.launch {
            val result = runCatching {
                val cookies = runCatching { CookieManager.getInstance().getCookie(url) }.getOrNull()
                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 12_000
                    readTimeout = 30_000
                    instanceFollowRedirects = true
                    if (!userAgent.isNullOrBlank()) setRequestProperty("User-Agent", userAgent)
                    if (!cookies.isNullOrBlank()) setRequestProperty("Cookie", cookies)
                }
                try {
                    if (conn.responseCode !in 200..299) error("HTTP ${conn.responseCode}")
                    val total = conn.contentLengthLong
                    val savedUri = saveStream(context, conn.inputStream, fileName, resolvedMime, total)
                    savedUri
                } finally {
                    conn.disconnect()
                }
            }

            withContext(Dispatchers.Main) {
                activeJob = null
                result.onSuccess { uri ->
                    Feel.done()
                    progress = 1f
                    shown = DownloadShown.Done(uri, fileName, resolvedMime)
                    scheduleHide(12_000L)
                }.onFailure {
                    Feel.refuse()
                    onFailed("The download didn't finish")
                    shown = DownloadShown.Failed
                    scheduleHide(3_000L)
                }
            }
        }
    }

    private suspend fun saveStream(
        context: Context,
        input: java.io.InputStream,
        fileName: String,
        mimeType: String,
        totalBytes: Long,
    ): Uri {
        val buf = ByteArray(16 * 1024)
        var readSoFar = 0L

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: error("Could not create download entry")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                        readSoFar += n
                        if (totalBytes > 0) {
                            val frac = (readSoFar.toFloat() / totalBytes.toFloat()).coerceIn(0.04f, 0.99f)
                            withContext(Dispatchers.Main) { progress = frac }
                        }
                    }
                } ?: error("Could not open output stream")
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                return uri
            } catch (t: Throwable) {
                resolver.delete(uri, null, null)
                throw t
            }
        } else {
            val dir = File(context.filesDir, "downloads").apply { mkdirs() }
            var target = File(dir, fileName)
            var count = 2
            val stem = target.nameWithoutExtension
            val ext = target.extension
            while (target.exists()) {
                target = File(dir, if (ext.isEmpty()) "$stem $count" else "$stem $count.$ext")
                count++
            }
            target.outputStream().use { out ->
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    out.write(buf, 0, n)
                    readSoFar += n
                    if (totalBytes > 0) {
                        val frac = (readSoFar.toFloat() / totalBytes.toFloat()).coerceIn(0.04f, 0.99f)
                        withContext(Dispatchers.Main) { progress = frac }
                    }
                }
            }
            return androidx.core.content.FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                target,
            )
        }
    }

    fun cancel() {
        activeJob?.cancel()
        activeJob = null
        hideJob?.cancel()
        Feel.tick()
        shown = null
    }

    fun dismiss() {
        hideJob?.cancel()
        shown = null
    }

    private fun scheduleHide(ms: Long) {
        hideJob?.cancel()
        hideJob = Store.ioScope.launch {
            delay(ms)
            withContext(Dispatchers.Main) { shown = null }
        }
    }
}
