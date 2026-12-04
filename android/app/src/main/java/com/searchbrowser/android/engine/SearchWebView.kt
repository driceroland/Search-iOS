package com.searchbrowser.android.engine

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.webkit.CookieManager
import android.webkit.WebSettings
import android.webkit.WebView
import androidx.webkit.ProfileStore
import androidx.webkit.ScriptHandler
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.searchbrowser.android.data.Prefs
import kotlin.math.abs

sealed class ScrollEvent {
    data class By(val dyPx: Float) : ScrollEvent()
    data object Top : ScrollEvent()
    data object Rest : ScrollEvent()
}

data class SwipeProgress(
    val active: Boolean = false,
    val isBack: Boolean = true,
    val fraction: Float = 0f,
)

/**
 * Custom hardware-accelerated Android System WebView subclass tuned for Search:
 * - Zero-jank scroll delta reporting for Pill fold + custom pull-to-refresh
 * - Long-press link detection for live Peek preview
 * - Optional Swipe Anywhere back/forward with horizontal-scroll awareness
 * - Document-start script injection via androidx.webkit (Shield, YouTubeAds, Veils, Dusk)
 * - Isolated Private Profile via ProfileStore when supported
 */
@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class SearchWebView(
    context: Context,
    val isPrivate: Boolean,
) : WebView(context) {

    var onScrollEvent: ((ScrollEvent) -> Unit)? = null
    var onPullProgress: ((Float) -> Unit)? = null
    var onPullRefresh: (() -> Unit)? = null
    var onPeekLink: ((String) -> Unit)? = null
    var onSwipeProgress: ((SwipeProgress) -> Unit)? = null
    var onSwipeNavigate: ((Boolean) -> Unit)? = null
    var isZapActive: () -> Boolean = { false }
    var isPeekMode: Boolean = false
    var onPeekTap: (() -> Unit)? = null

    private val defaultUserAgent: String
    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop
    private val density = context.resources.displayMetrics.density
    private val pullReachPx = 80f * density
    private val swipeReachPx = 110f * density
    private val edgeDeadzonePx = 28f * density

    private val docStartHandlers = mutableListOf<ScriptHandler>()
    private val mainHandler = Handler(Looper.getMainLooper())

    // Touch tracking
    private var downX = 0f
    private var downY = 0f
    private var lastY = 0f
    private var downTime = 0L
    private var startedAtTop = false
    private var pulling = false
    private var swiping = false
    private var swipeBack = true
    private var swipeDecided = false
    private var longPressTriggered = false
    private var longPressRunnable: Runnable? = null

    init {
        setBackgroundColor(Color.TRANSPARENT)
        overScrollMode = OVER_SCROLL_NEVER
        isVerticalScrollBarEnabled = true
        isHorizontalScrollBarEnabled = false

        // Isolated cookie/storage profile for Private Tabs on modern Android WebView
        if (isPrivate && WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            runCatching {
                WebViewCompat.setProfile(this, PRIVATE_PROFILE_NAME)
            }
        }

        defaultUserAgent = settings.userAgentString
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            javaScriptCanOpenWindowsAutomatically = true
            setSupportMultipleWindows(true)
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = true
            builtInZoomControls = true
            displayZoomControls = false
            useWideViewPort = true
            loadWithOverviewMode = true
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            cacheMode = if (isPrivate) WebSettings.LOAD_NO_CACHE else WebSettings.LOAD_DEFAULT
        }
        // Let Dusk own smart darkening instead of Android's algorithmic inversion
        if (WebViewFeature.isFeatureSupported(WebViewFeature.ALGORITHMIC_DARKENING)) {
            runCatching { WebSettingsCompat.setAlgorithmicDarkeningAllowed(settings, false) }
        }

        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        cm.setAcceptThirdPartyCookies(this, !isPrivate)
    }

    fun applyDesktopMode(desktop: Boolean) {
        val targetUa = if (desktop) DESKTOP_UA else defaultUserAgent
        if (settings.userAgentString != targetUa) {
            settings.userAgentString = targetUa
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
        }
    }

    fun applyTextZoom(zoom: Double) {
        val pct = (zoom * 100.0).toInt().coerceIn(50, 300)
        if (settings.textZoom != pct) {
            settings.textZoom = pct
        }
    }

    /**
     * Installs document-start scripts using WebViewCompat.addDocumentStartJavaScript
     * (runs before page scripts & first frame, matching WKUserScript(.atDocumentStart)).
     */
    fun setDocumentStartScripts(scripts: List<String>) {
        docStartHandlers.forEach { runCatching { it.remove() } }
        docStartHandlers.clear()

        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) return
        val origins = setOf("*")
        for (js in scripts) {
            if (js.isBlank()) continue
            runCatching {
                val handler = WebViewCompat.addDocumentStartJavaScript(this, js, origins)
                docStartHandlers.add(handler)
            }
        }
    }

    fun captureSnapshot(fillColor: Int): Bitmap? {
        if (width <= 0 || height <= 0) return null
        return runCatching {
            val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.RGB_565)
            val canvas = Canvas(bmp)
            canvas.drawColor(fillColor)
            canvas.translate(-scrollX.toFloat(), -scrollY.toFloat())
            draw(canvas)
            bmp
        }.getOrNull()
    }

    override fun onScrollChanged(l: Int, t: Int, oldl: Int, oldt: Int) {
        super.onScrollChanged(l, t, oldl, oldt)
        if (isPeekMode) return
        val dy = (t - oldt).toFloat()
        if (t <= 2) {
            onScrollEvent?.invoke(ScrollEvent.Top)
        } else if (abs(dy) > 0.5f) {
            onScrollEvent?.invoke(ScrollEvent.By(dy))
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (isPeekMode) {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.x
                    downY = event.y
                    downTime = System.currentTimeMillis()
                }
                MotionEvent.ACTION_UP -> {
                    val moved = abs(event.x - downX) > touchSlop || abs(event.y - downY) > touchSlop
                    if (!moved && System.currentTimeMillis() - downTime < 350) {
                        onPeekTap?.invoke()
                        return true
                    }
                }
            }
            return super.onTouchEvent(event)
        }

        if (isZapActive()) {
            return super.onTouchEvent(event)
        }

        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                downX = event.x
                downY = event.y
                lastY = event.y
                downTime = System.currentTimeMillis()
                startedAtTop = scrollY <= 2
                pulling = false
                swiping = false
                swipeDecided = false
                longPressTriggered = false
                scheduleLongPress(event.x, event.y)
            }

            MotionEvent.ACTION_MOVE -> {
                val dx = event.x - downX
                val dy = event.y - downY
                val stepDy = lastY - event.y
                lastY = event.y

                if (abs(dx) > touchSlop || abs(dy) > touchSlop) {
                    cancelPeekLongPress()
                }

                // Pull to refresh at top of page
                if (startedAtTop && !swiping && dy > touchSlop && abs(dy) > abs(dx) * 1.3f && scrollY <= 2) {
                    pulling = true
                    val p = ((dy - touchSlop) / pullReachPx).coerceIn(0f, 1.15f)
                    onPullProgress?.invoke(p.coerceAtMost(1f))
                } else if (pulling) {
                    val p = ((dy - touchSlop) / pullReachPx).coerceIn(0f, 1f)
                    onPullProgress?.invoke(p)
                }

                // Swipe anywhere to go back / forward
                if (!pulling && !swipeDecided && Prefs.swipeAnywhere && (abs(dx) > touchSlop * 1.5f || abs(dy) > touchSlop * 1.5f)) {
                    swipeDecided = true
                    val awayFromEdge = downX > edgeDeadzonePx && downX < width - edgeDeadzonePx
                    val clearlySideways = abs(dx) > abs(dy) * 1.6f
                    val wantBack = dx > 0
                    val canNav = if (wantBack) canGoBack() else canGoForward()
                    val pageScrollsSide = canScrollHorizontally(if (wantBack) -1 else 1)
                    if (awayFromEdge && clearlySideways && canNav && !pageScrollsSide) {
                        swiping = true
                        swipeBack = wantBack
                    }
                }

                if (swiping) {
                    val travel = dx * (if (swipeBack) 1f else -1f)
                    onSwipeProgress?.invoke(
                        SwipeProgress(
                            active = true,
                            isBack = swipeBack,
                            fraction = (travel / swipeReachPx).coerceAtLeast(0f),
                        )
                    )
                }

                if (!pulling && !swiping && scrollY > 2 && abs(stepDy) > 0.5f) {
                    onScrollEvent?.invoke(ScrollEvent.By(stepDy))
                }
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                cancelPeekLongPress()
                val dx = event.x - downX
                val dy = event.y - downY
                if (pulling) {
                    val shouldRefresh = event.actionMasked == MotionEvent.ACTION_UP &&
                        (dy - touchSlop) >= pullReachPx
                    pulling = false
                    onPullProgress?.invoke(0f)
                    if (shouldRefresh) onPullRefresh?.invoke()
                }
                if (swiping) {
                    val travel = dx * (if (swipeBack) 1f else -1f)
                    val shouldNav = event.actionMasked == MotionEvent.ACTION_UP && travel >= swipeReachPx
                    val backDir = swipeBack
                    swiping = false
                    onSwipeProgress?.invoke(SwipeProgress(active = false))
                    if (shouldNav) onSwipeNavigate?.invoke(backDir)
                }
                onScrollEvent?.invoke(ScrollEvent.Rest)
                if (longPressTriggered) {
                    longPressTriggered = false
                    return true
                }
            }
        }

        return super.onTouchEvent(event)
    }

    private fun scheduleLongPress(x: Float, y: Float) {
        cancelPeekLongPress()
        val r = Runnable {
            if (pulling || swiping || isZapActive()) return@Runnable
            val hit = hitTestResult
            val directUrl = when (hit.type) {
                HitTestResult.SRC_ANCHOR_TYPE, HitTestResult.SRC_IMAGE_ANCHOR_TYPE -> hit.extra
                else -> null
            }
            if (!directUrl.isNullOrBlank() && (directUrl.startsWith("http://") || directUrl.startsWith("https://"))) {
                triggerPeek(directUrl)
                return@Runnable
            }
            // Fallback DOM probe for complex SPA links (e.g. cards with nested spans/divs)
            val cssX = x / density
            val cssY = y / density
            val probe = "(function(x,y){var e=document.elementFromPoint(x,y);var a=e&&e.closest&&e.closest('a[href]');return a&&/^https?:/.test(a.href)?a.href:null;})($cssX,$cssY)"
            evaluateJavascript(probe) { res ->
                val cleaned = res?.trim()?.removeSurrounding("\"")
                if (!cleaned.isNullOrBlank() && cleaned != "null" && cleaned.startsWith("http")) {
                    triggerPeek(cleaned)
                }
            }
        }
        longPressRunnable = r
        // Fire slightly before Android WebView's 400ms text-selection long-press threshold
        mainHandler.postDelayed(r, 350L)
    }

    private fun triggerPeek(url: String) {
        longPressTriggered = true
        // Cancel any pending WebView long-press selection before Peek appears
        val now = android.os.SystemClock.uptimeMillis()
        val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, downX, downY, 0)
        super.onTouchEvent(cancel)
        cancel.recycle()
        onPeekLink?.invoke(url)
    }

    private fun cancelPeekLongPress() {
        longPressRunnable?.let { mainHandler.removeCallbacks(it) }
        longPressRunnable = null
    }

    fun teardown() {
        cancelPeekLongPress()
        docStartHandlers.forEach { runCatching { it.remove() } }
        docStartHandlers.clear()
        onScrollEvent = null
        onPullProgress = null
        onPullRefresh = null
        onPeekLink = null
        onSwipeProgress = null
        onSwipeNavigate = null
        stopLoading()
        onPause()
        pauseTimers()
        loadUrl("about:blank")
        removeAllViews()
        destroy()
    }

    companion object {
        const val PRIVATE_PROFILE_NAME = "SearchPrivateProfile"
        const val DESKTOP_UA =
            "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        fun clearPrivateProfile() {
            if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
                runCatching {
                    ProfileStore.getInstance().deleteProfile(PRIVATE_PROFILE_NAME)
                }
            }
        }
    }
}
