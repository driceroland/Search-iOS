package com.searchbrowser.android.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import android.webkit.WebView
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap

/**
 * Off-thread favicon probe, download, square 96px PNG caching (7-day freshness),
 * matching Icons.swift.
 */
object Favicons {
    private val memory = ConcurrentHashMap<String, Bitmap>()
    private val busy = ConcurrentHashMap.newKeySet<String>()
    private val missing = ConcurrentHashMap.newKeySet<String>()
    private val absent = ConcurrentHashMap.newKeySet<String>()

    var revision by mutableIntStateOf(0)
        private set

    var onArrived: ((String, Bitmap) -> Unit)? = null

    private val folder: File
        get() = File(Store.folder, "icons").apply { if (!exists()) mkdirs() }

    private fun file(key: String): File = File(folder, "$key.png")

    fun key(urlString: String?): String? {
        if (urlString.isNullOrBlank()) return null
        val uri = runCatching { Uri.parse(urlString) }.getOrNull() ?: return null
        val host = uri.host?.lowercase()?.takeIf { it.isNotEmpty() } ?: return null
        val bare = if (host.startsWith("www.")) host.removePrefix("www.") else host
        val port = uri.port
        return if (port > 0) "${bare}_$port" else bare
    }

    fun forgetAll() {
        memory.clear()
        missing.clear()
        absent.clear()
        Store.ioScope.launch {
            folder.deleteRecursively()
        }
        revision++
    }

    fun cached(urlString: String?): Bitmap? {
        val k = key(urlString) ?: return null
        memory[k]?.let { return it }
        if (absent.contains(k)) return null
        val f = file(k)
        if (!f.exists()) {
            absent.add(k)
            return null
        }
        val bmp = BitmapFactory.decodeFile(f.absolutePath)
        if (bmp != null) {
            memory[k] = bmp
            return bmp
        }
        absent.add(k)
        return null
    }

    private fun isFresh(key: String): Boolean {
        val f = file(key)
        if (!f.exists()) return false
        return System.currentTimeMillis() - f.lastModified() < 7L * 86_400_000L
    }

    fun fetch(webView: WebView, urlString: String?, isPrivate: Boolean, onIcon: (Bitmap) -> Unit) {
        if (urlString == null || !urlString.startsWith("http", ignoreCase = true)) return
        val k = key(urlString) ?: return
        if (isFresh(k)) {
            cached(urlString)?.let {
                onIcon(it)
                return
            }
        }
        if (busy.contains(k) || missing.contains(k)) return
        busy.add(k)

        webView.evaluateJavascript(PROBE_JS) { raw ->
            val declared = parseProbe(raw)
            val candidates = rank(declared, urlString)
            Store.ioScope.launch {
                download(candidates, k, keepOnDisk = !isPrivate)
            }
        }
    }

    fun prefetch(urlString: String?) {
        if (urlString == null || !urlString.startsWith("http", ignoreCase = true)) return
        val k = key(urlString) ?: return
        cached(urlString)?.let {
            onArrived?.invoke(k, it)
            return
        }
        if (busy.contains(k) || missing.contains(k)) return
        val uri = runCatching { Uri.parse(urlString) }.getOrNull() ?: return
        val host = uri.host ?: return
        val scheme = uri.scheme ?: "https"
        val portPart = if (uri.port > 0) ":${uri.port}" else ""
        val origin = "$scheme://$host$portPart"
        busy.add(k)
        Store.ioScope.launch {
            download(listOf("$origin/apple-touch-icon.png", "$origin/favicon.ico"), k, keepOnDisk = true)
        }
    }

    private suspend fun download(candidates: List<String>, key: String, keepOnDisk: Boolean) {
        try {
            for (candidate in candidates) {
                val bytes = fetchBytes(candidate) ?: continue
                val squared = squareBitmap(bytes) ?: continue
                memory[key] = squared.first
                absent.remove(key)
                if (keepOnDisk) {
                    Store.writeAtomic(file(key), squared.second)
                }
                withContext(Dispatchers.Main) {
                    onArrived?.invoke(key, squared.first)
                    revision++
                }
                return
            }
            missing.add(key)
        } finally {
            busy.remove(key)
        }
    }

    private fun fetchBytes(urlStr: String): ByteArray? = runCatching {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            connectTimeout = 6000
            readTimeout = 8000
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36")
        }
        try {
            if (conn.responseCode !in 200..299) return null
            val bytes = conn.inputStream.use { it.readBytes() }
            if (bytes.size in 61..2_000_000) bytes else null
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    private fun squareBitmap(bytes: ByteArray): Pair<Bitmap, ByteArray>? {
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        if (decoded.width <= 0 || decoded.height <= 0 || decoded.width > 4096 || decoded.height > 4096) {
            decoded.recycle()
            return null
        }
        val side = 96
        val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val scale = minOf(side.toFloat() / decoded.width, side.toFloat() / decoded.height)
        val w = decoded.width * scale
        val h = decoded.height * scale
        val left = (side - w) / 2f
        val top = (side - h) / 2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(decoded, null, RectF(left, top, left + w, top + h), paint)
        decoded.recycle()

        val baos = ByteArrayOutputStream()
        out.compress(Bitmap.CompressFormat.PNG, 100, baos)
        return out to baos.toByteArray()
    }

    private data class DeclaredIcon(val href: String, val rel: String, val sizes: String, val type: String, val media: String)

    private fun parseProbe(raw: String?): List<DeclaredIcon> {
        if (raw.isNullOrBlank() || raw == "null") return emptyList()
        return runCatching {
            val unquoted = if (raw.startsWith("\"")) org.json.JSONTokener(raw).nextValue().toString() else raw
            val arr = JSONArray(unquoted)
            List(arr.length()) { i ->
                val o = arr.getJSONObject(i)
                DeclaredIcon(
                    href = o.optString("href"),
                    rel = o.optString("rel"),
                    sizes = o.optString("sizes"),
                    type = o.optString("type"),
                    media = o.optString("media"),
                )
            }
        }.getOrDefault(emptyList())
    }

    private fun rank(declared: List<DeclaredIcon>, pageUrl: String): List<String> {
        val scored = mutableListOf<Pair<String, Int>>()
        for (entry in declared) {
            val href = entry.href
            if (!href.startsWith("http://", ignoreCase = true) && !href.startsWith("https://", ignoreCase = true)) continue
            if (entry.type.contains("svg") || href.lowercase().endsWith(".svg")) continue
            val darkOnly = entry.media.contains("prefers-color-scheme") && entry.media.contains("dark")
            var score = 25
            if (entry.rel.contains("apple-touch")) score = 44
            val px = entry.sizes.split(' ').mapNotNull { it.substringBefore('x').toIntOrNull() }.maxOrNull()
            if (px != null) {
                score = when {
                    px < 24 -> 10
                    px < 48 -> 42
                    px < 128 -> 50
                    px < 260 -> 52
                    else -> 20
                }
            }
            if (darkOnly) score -= 30
            scored.add(href to score)
        }
        val list = scored.sortedByDescending { it.second }.map { it.first }.toMutableList()
        val uri = runCatching { Uri.parse(pageUrl) }.getOrNull()
        val host = uri?.host
        if (host != null) {
            val scheme = uri.scheme ?: "https"
            val portPart = if (uri.port > 0) ":${uri.port}" else ""
            list.add("$scheme://$host$portPart/favicon.ico")
        }
        return list.distinct()
    }

    private val PROBE_JS = """
        (function () {
          var out = [];
          var links = document.querySelectorAll('link[rel]');
          for (var i = 0; i < links.length; i++) {
            var l = links[i];
            var rel = (l.getAttribute('rel') || '').toLowerCase();
            if (rel.indexOf('icon') < 0) continue;
            out.push({
              href: l.href,
              rel: rel,
              sizes: (l.getAttribute('sizes') || '').toLowerCase(),
              type: (l.getAttribute('type') || '').toLowerCase(),
              media: (l.getAttribute('media') || '').toLowerCase()
            });
          }
          return JSON.stringify(out);
        })();
    """.trimIndent()
}
