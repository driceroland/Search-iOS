package com.searchbrowser.android.browser

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Bundle
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Store
import com.searchbrowser.android.engine.ScrollEvent
import com.searchbrowser.android.engine.SearchWebView
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

data class TabFailure(
    val url: String,
    val reason: String,
)

/**
 * Isolated scroll-fold state so scrolling a page at 120Hz only recomposes the Pill
 * and never the rest of the screen (matching Chrome in Browser.swift).
 */
class ChromeState {
    var fold by mutableFloatStateOf(0f)
        private set

    var folded by mutableStateOf(false)
        private set

    private val travelPx = 132f

    fun follow(event: ScrollEvent) {
        when (event) {
            is ScrollEvent.By -> {
                val next = (fold + event.dyPx / travelPx).coerceIn(0f, 1f)
                if (next != fold) fold = next
            }
            ScrollEvent.Top -> unfold()
            ScrollEvent.Rest -> {
                val target = if (fold > 0.5f) 1f else 0f
                folded = target == 1f
                fold = target
            }
        }
    }

    fun unfold() {
        folded = false
        if (fold != 0f) fold = 0f
    }
}

/**
 * One Tab per page, with lazy WebView creation so restoring 30 tabs at launch costs zero memory
 * until each tab is actually visited (matching Tab.swift).
 */
class Tab(
    val id: String = UUID.randomUUID().toString(),
    val isPrivate: Boolean = false,
    val key: String = UUID.randomUUID().toString(),
) {
    var webView: SearchWebView? = null
        private set

    var title by mutableStateOf("")
    var address by mutableStateOf<String?>(null)
    var progress by mutableFloatStateOf(0f)
    var loading by mutableStateOf(false)
    var canGoBack by mutableStateOf(false)
    var canGoForward by mutableStateOf(false)

    /** Sampled colour at the top of the page for the status bar band. */
    var edgeColor by mutableStateOf<Int?>(null)
    /** Sampled colour at the bottom/ground of the page behind the Pill. */
    var bottomEdgeColor by mutableStateOf<Int?>(null)
    var snapshot by mutableStateOf<Bitmap?>(null)
    var icon by mutableStateOf<Bitmap?>(null)

    // Pin fields (synced with Search Mac / SYNC.md)
    var pin by mutableStateOf<String?>(null)
    var pinId: String? = null
    var pinHome: String? = null
    var pinName: String? = null

    var reading by mutableStateOf(false)
    var dusked by mutableStateOf(false)
    var duskNative: Boolean? = null
    var textZoom by mutableDoubleStateOf(1.0)
    var failure by mutableStateOf<TabFailure?>(null)
    var pull by mutableFloatStateOf(0f)
    var waking by mutableStateOf(false)
    var hasCommittedPage: Boolean = false
    var seenMs: Long = System.currentTimeMillis()

    var pendingUrl: String? = null
        private set
    private var savedBundle: Bundle? = null
    private var lastEdgeReadMs: Long = 0L

    val isBlank: Boolean get() = address == null

    val label: String
        get() = when {
            title.isNotBlank() -> title
            address != null -> Address.pretty(address!!)
            else -> "New tab"
        }

    val letter: String
        get() = address?.let { Address.host(it).firstOrNull()?.uppercase() } ?: ""

    val short: String
        get() = address?.let { Address.host(it) } ?: "Search or enter an address"

    val isInsecureHttp: Boolean
        get() = address?.startsWith("http://", ignoreCase = true) == true

    fun attachWebView(view: SearchWebView) {
        webView = view
    }

    fun ensureWebView(context: Context, configure: (SearchWebView) -> Unit): SearchWebView {
        webView?.let { return it }
        val created = SearchWebView(context, isPrivate)
        webView = created
        configure(created)
        return created
    }

    fun go(url: String, context: Context, configure: (SearchWebView) -> Unit) {
        pendingUrl = null
        failure = null
        reading = false
        address = url
        title = ""
        val wv = ensureWebView(context, configure)
        wv.loadUrl(url)
    }

    fun restore(url: String, title: String, bundleBytes: ByteArray? = null) {
        pendingUrl = url
        address = url
        this.title = title
        if (bundleBytes != null) {
            savedBundle = bytesToBundle(bundleBytes)
        }
        snapshot = Snapshots.read(key)
    }

    fun wake(context: Context, configure: (SearchWebView) -> Unit) {
        val url = pendingUrl ?: return
        pendingUrl = null
        waking = snapshot != null
        val wv = ensureWebView(context, configure)
        val b = savedBundle
        savedBundle = null
        if (b != null) {
            val restored = wv.restoreState(b)
            if (restored == null || wv.url.isNullOrBlank()) {
                wv.loadUrl(url)
            }
        } else {
            wv.loadUrl(url)
        }
    }

    fun saveStateBytes(): ByteArray? {
        val wv = webView ?: return savedBundle?.let(::bundleToBytes)
        val bundle = Bundle()
        wv.saveState(bundle)
        val bytes = bundleToBytes(bundle)
        return if (bytes.size < 256_000) bytes else null
    }

    fun reload() {
        failure = null
        reading = false
        webView?.reload()
    }

    fun stop() {
        webView?.stopLoading()
    }

    fun back() {
        if (webView?.canGoBack() == true) webView?.goBack()
    }

    fun forward() {
        if (webView?.canGoForward() == true) webView?.goForward()
    }

    fun backList(): List<Pair<Int, Pair<String, String>>> {
        val list = webView?.copyBackForwardList() ?: return emptyList()
        val cur = list.currentIndex
        if (cur <= 0) return emptyList()
        return (cur - 1 downTo 0).take(20).map { idx ->
            val item = list.getItemAtIndex(idx)
            val steps = idx - cur // negative
            steps to ((item.title?.takeIf { it.isNotBlank() } ?: Address.pretty(item.url)) to item.url)
        }
    }

    fun forwardList(): List<Pair<Int, Pair<String, String>>> {
        val list = webView?.copyBackForwardList() ?: return emptyList()
        val cur = list.currentIndex
        if (cur < 0 || cur >= list.size - 1) return emptyList()
        return (cur + 1 until list.size).take(20).map { idx ->
            val item = list.getItemAtIndex(idx)
            val steps = idx - cur // positive
            steps to ((item.title?.takeIf { it.isNotBlank() } ?: Address.pretty(item.url)) to item.url)
        }
    }

    fun goSteps(steps: Int) {
        webView?.goBackOrForward(steps)
    }

    fun capture(isDark: Boolean) {
        val wv = webView ?: return
        if (isBlank || wv.width <= 0 || wv.height <= 0) return
        val fill = if (isDark) Color.rgb(28, 28, 28) else Color.WHITE
        val bmp = wv.captureSnapshot(fill) ?: return
        snapshot = bmp
        if (!isPrivate) Snapshots.write(bmp, key)
    }

    /**
     * Reads the background colour at the very top of the page (matching Tab.readEdge in Tab.swift)
     * so the status bar seamlessly matches the page header.
     */
    fun readEdge(force: Boolean = true) {
        if (isBlank || failure != null) {
            edgeColor = null
            bottomEdgeColor = null
            return
        }
        val wv = webView ?: return
        val now = System.currentTimeMillis()
        if (!force && now - lastEdgeReadMs < 180L) return
        lastEdgeReadMs = now
        wv.evaluateJavascript(EDGE_SCRIPT) { raw ->
            val cleaned = raw?.trim()?.removeSurrounding("\"")
            val parts = cleaned?.split("|") ?: emptyList()
            val topParsed = parseCssColor(parts.getOrNull(0))
            val botParsed = parseCssColor(parts.getOrNull(1))
            if (topParsed != edgeColor) edgeColor = topParsed
            if (botParsed != bottomEdgeColor) bottomEdgeColor = botParsed
        }
    }

    fun close() {
        Snapshots.remove(key)
        webView?.teardown()
        webView = null
        snapshot = null
    }

    companion object {
        private val EDGE_SCRIPT = """
            (function(){
              var pen = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
              function rgb(c){ if (!c || /^rgba?\(/.test(c)) return c;
                pen.clearRect(0, 0, 1, 1); pen.fillStyle = 'rgba(0,0,0,0)'; pen.fillStyle = c; pen.fillRect(0, 0, 1, 1);
                var d = pen.getImageData(0, 0, 1, 1).data; return 'rgba(' + d[0] + ',' + d[1] + ',' + d[2] + ',' + (d[3] / 255) + ')'; }
              function bg(e){ while (e && e.nodeType === 1) {
                var c = rgb(getComputedStyle(e).backgroundColor);
                var m = c && c.match(/rgba?\(([^)]+)\)/);
                if (m) { var p = m[1].split(','); if (p.length < 4 || parseFloat(p[3]) > 0.5) return c; }
                e = e.parentElement; } return null; }
              function sampleAt(y) {
                var w = window.innerWidth, picks = [6, w / 2, w - 6], seen = {};
                for (var i = 0; i < picks.length; i++) {
                  var c = bg(document.elementFromPoint(picks[i], y));
                  if (c) { seen[c] = (seen[c] || 0) + 1; if (seen[c] > 1) return c; }
                }
                return bg(document.elementFromPoint(6, y)) || bg(document.body) || bg(document.documentElement) || '';
              }
              var top = sampleAt(1);
              var bot = sampleAt(Math.max(1, window.innerHeight - 2));
              return top + '|' + bot;
            })()
        """.trimIndent()

        fun parseCssColor(css: String?): Int? {
            if (css.isNullOrBlank() || css == "null") return null
            val open = css.indexOf('(')
            val close = css.lastIndexOf(')')
            if (open < 0 || close <= open) return null
            val parts = css.substring(open + 1, close).split(',').mapNotNull { it.trim().toDoubleOrNull() }
            if (parts.size < 3) return null
            val alpha = if (parts.size > 3) parts[3] else 1.0
            if (alpha <= 0.5) return null
            val r = parts[0].toInt().coerceIn(0, 255)
            val g = parts[1].toInt().coerceIn(0, 255)
            val b = parts[2].toInt().coerceIn(0, 255)
            return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
        }

        private fun bundleToBytes(bundle: Bundle): ByteArray {
            val parcel = android.os.Parcel.obtain()
            return try {
                bundle.writeToParcel(parcel, 0)
                parcel.marshall()
            } finally {
                parcel.recycle()
            }
        }

        private fun bytesToBundle(bytes: ByteArray): Bundle? {
            val parcel = android.os.Parcel.obtain()
            return try {
                parcel.unmarshall(bytes, 0, bytes.size)
                parcel.setDataPosition(0)
                Bundle.CREATOR.createFromParcel(parcel)
            } catch (_: Throwable) {
                null
            } finally {
                parcel.recycle()
            }
        }
    }
}

/**
 * Small JPEG page snapshots kept on disk between launches for instant Cards & Tab Walk previews.
 */
object Snapshots {
    private val folder: File
        get() = File(Store.folder, "snapshots").apply { if (!exists()) mkdirs() }

    private fun file(key: String): File = File(folder, "$key.jpg")

    fun read(key: String): Bitmap? {
        val f = file(key)
        if (!f.exists()) return null
        val bmp = BitmapFactory.decodeFile(f.absolutePath) ?: return null
        if (isAllBlack(bmp)) {
            bmp.recycle()
            remove(key)
            return null
        }
        return bmp
    }

    private fun isAllBlack(bmp: Bitmap): Boolean {
        val small = Bitmap.createScaledBitmap(bmp, 8, 8, false)
        val pixels = IntArray(64)
        small.getPixels(pixels, 0, 8, 0, 0, 8, 8)
        small.recycle()
        return pixels.all { px ->
            ((px shr 16) and 0xFF) < 4 && ((px shr 8) and 0xFF) < 4 && (px and 0xFF) < 4
        }
    }

    fun write(bmp: Bitmap, key: String) {
        val target = file(key)
        val copy = bmp.copy(Bitmap.Config.RGB_565, false) ?: return
        Store.ioScope.launch {
            runCatching {
                val scaled = if (copy.width > 720) {
                    val h = (copy.height * 720f / copy.width).toInt().coerceAtLeast(1)
                    Bitmap.createScaledBitmap(copy, 720, h, true).also { copy.recycle() }
                } else copy
                val baos = ByteArrayOutputStream()
                scaled.compress(Bitmap.CompressFormat.JPEG, 72, baos)
                scaled.recycle()
                Store.writeAtomic(target, baos.toByteArray())
            }
        }
    }

    fun remove(key: String) {
        val target = file(key)
        Store.ioScope.launch { target.delete() }
    }

    fun prune(keepingKeys: Set<String>) {
        Store.ioScope.launch {
            folder.listFiles()?.forEach { f ->
                val k = f.nameWithoutExtension
                if (!keepingKeys.contains(k)) f.delete()
            }
        }
    }
}
