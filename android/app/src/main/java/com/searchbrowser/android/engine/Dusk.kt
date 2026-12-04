package com.searchbrowser.android.engine

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.webkit.WebView
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.data.Store
import org.json.JSONObject
import kotlin.math.pow

/**
 * Dusk: Smart dark pages for sites that have no dark look of their own.
 * Faithful port of Search-iOS Dusk.swift + DuskColours.swift.
 */
object Dusk {
    private const val KEY_ON = "dusk.on"
    private const val KEY_SITES = "dusk.sites"

    var on: Boolean = false
        set(value) {
            val changed = field != value
            field = value
            Store.prefs.edit().putBoolean(KEY_ON, value).apply()
            if (changed) revision++
        }

    var revision by mutableIntStateOf(0)
        private set

    /** True whenever the app UI itself is currently dark. */
    @Volatile
    var frameIsDark: Boolean = false

    /** Per-site overrides chosen by the user (true = force dark, false = force light). */
    private val sites: MutableMap<String, Boolean> = mutableMapOf()

    /** Session-only measured results: true = natively dark, false = light. */
    private val seen: MutableMap<String, Boolean> = mutableMapOf()

    val active: Boolean get() = on

    fun init() {
        on = Store.prefs.getBoolean(KEY_ON, false)
        val raw = Store.prefs.getString(KEY_SITES, null)
        if (!raw.isNullOrEmpty()) {
            runCatching {
                val obj = JSONObject(raw)
                obj.keys().forEach { k -> sites[k] = obj.getBoolean(k) }
            }
        }
    }

    fun host(url: String?): String? {
        if (url.isNullOrBlank()) return null
        val uri = runCatching { Uri.parse(url) }.getOrNull() ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme != "http" && scheme != "https") return null
        val h = uri.host?.lowercase() ?: return null
        if (h.isEmpty()) return null
        return if (h.startsWith("www.")) h.removePrefix("www.") else h
    }

    fun relook(isDark: Boolean) {
        val changed = frameIsDark != isDark
        frameIsDark = isDark
        if (changed) {
            seen.clear()
            revision++
        }
    }

    fun choose(darkened: Boolean, host: String, nativeDark: Boolean?) {
        val measuredDarken = !(nativeDark ?: false)
        if (darkened == measuredDarken) {
            sites.remove(host)
        } else {
            sites[host] = darkened
        }
        saveSites()
        revision++
    }

    private fun saveSites() {
        val obj = JSONObject()
        sites.forEach { (k, v) -> obj.put(k, v) }
        Store.prefs.edit().putString(KEY_SITES, obj.toString()).apply()
    }

    fun saw(host: String, dark: Boolean) {
        seen[host] = dark
    }

    fun wanted(host: String?): Boolean {
        if (!active || !frameIsDark || host == null) return false
        sites[host]?.let { return it }
        return seen[host] == false
    }

    fun unsure(host: String?): Boolean {
        if (!active || !frameIsDark || host == null || sites.containsKey(host)) return false
        return seen[host] != false
    }

    fun filters(host: String): Boolean = host != "docs.google.com"

    fun script(context: Context, host: String?, light: Boolean = false): String? {
        if (host == null) return null
        if (!wanted(host) && !(light && active && frameIsDark && sites[host] != false)) return null
        val engine = JsAssets.load(context, "dusk_engine.js")
        return "($engine)(${configJson(host, light = light)});"
    }

    fun update(context: Context, host: String?): String = script(context, host) ?: LET_GO

    fun forced(context: Context, host: String, enable: Boolean): String {
        return if (enable) {
            val engine = JsAssets.load(context, "dusk_engine.js")
            "($engine)(${configJson(host, chosen = true)});"
        } else {
            "window.__officeDusk && window.__officeDusk.force(false);"
        }
    }

    const val LET_GO = "window.__officeDusk && window.__officeDusk.update({ on: false });"

    private fun configJson(host: String, light: Boolean = false, chosen: Boolean? = null): String {
        val known: Boolean? = if (light) false else seen[host]
        val choice = chosen ?: sites[host]
        return JSONObject().apply {
            put("on", true)
            put("dark", frameIsDark)
            put("host", host)
            put("mode", "colours")
            put("filter", filters(host))
            put("choice", choice ?: JSONObject.NULL)
            put("known", known ?: JSONObject.NULL)
        }.toString()
    }

    /**
     * Measures whether a rendered WebView is natively dark by sampling a 48px bitmap,
     * matching Dusk.look(at:) in Dusk.swift.
     */
    fun look(webView: WebView): Boolean? {
        if (!webView.isAttachedToWindow || webView.width <= 0 || webView.height <= 0) return null
        val w = 48
        val h = (48f * webView.height / webView.width).toInt().coerceIn(24, 128)
        return try {
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val scale = w.toFloat() / webView.width.toFloat()
            canvas.scale(scale, scale)
            canvas.translate(-webView.scrollX.toFloat(), -webView.scrollY.toFloat())
            webView.draw(canvas)

            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            bmp.recycle()

            var opaque = 0
            var lit = 0
            for (px in pixels) {
                val a = (px ushr 24) and 0xFF
                if (a < 128) continue
                opaque++
                val r = linear((px shr 16) and 0xFF)
                val g = linear((px shr 8) and 0xFF)
                val b = linear(px and 0xFF)
                if (0.2126 * r + 0.7152 * g + 0.0722 * b > 0.35) lit++
            }
            if (opaque * 2 < pixels.size) return null
            lit * 2 < opaque
        } catch (_: Throwable) {
            null
        }
    }

    private fun linear(c: Int): Double {
        val v = c / 255.0
        return if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4)
    }
}
