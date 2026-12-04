package com.searchbrowser.android.browser

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.print.PrintAttributes
import android.print.PrintManager
import android.util.Base64
import android.view.View
import android.webkit.CookieManager
import android.webkit.GeolocationPermissions
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.Choice
import com.searchbrowser.android.data.DevicePage
import com.searchbrowser.android.data.DeviceTabs
import com.searchbrowser.android.data.Downloads
import com.searchbrowser.android.data.Engine
import com.searchbrowser.android.data.Favicons
import com.searchbrowser.android.data.FolderSync
import com.searchbrowser.android.data.History
import com.searchbrowser.android.data.PinDef
import com.searchbrowser.android.data.Prefs
import com.searchbrowser.android.data.SearchSite
import com.searchbrowser.android.data.SitePrefs
import com.searchbrowser.android.data.SiteSearch
import com.searchbrowser.android.data.Sites
import com.searchbrowser.android.data.Store
import com.searchbrowser.android.data.Suggestion
import com.searchbrowser.android.data.Veil
import com.searchbrowser.android.data.Zap
import com.searchbrowser.android.data.Zapping
import com.searchbrowser.android.design.Feel
import com.searchbrowser.android.design.tr
import com.searchbrowser.android.engine.Dusk
import com.searchbrowser.android.engine.Reader
import com.searchbrowser.android.engine.SearchWebView
import com.searchbrowser.android.engine.Shield
import com.searchbrowser.android.engine.SwipeProgress
import com.searchbrowser.android.engine.YouTubeAds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

@Serializable
data class SessionEntry(
    val url: String,
    val title: String = "",
    val pin: String? = null,
    val key: String? = null,
    val seenMs: Long? = null,
    val pinId: String? = null,
    val home: String? = null,
    val pinName: String? = null,
    val stateBase64: String? = null,
)

@Serializable
data class SessionShape(
    val tabs: List<SessionEntry> = emptyList(),
    val active: Int = 0,
)

data class PeekState(
    val id: String = UUID.randomUUID().toString(),
    val tab: Tab,
    val url: String,
)

data class ToastMessage(
    val text: String,
    val actionLabel: String? = null,
    val action: (() -> Unit)? = null,
)

/**
 * Core browser controller matching Browser.swift: manages tabs, pins, private tabs,
 * suggestions, Peek, Hide Elements (Zap), Dusk, Shield, Reader, Find in Page,
 * Downloads, Bookmarks, Folder Sync, and Session restoration.
 */
class Browser(val appContext: Context) {

    val tabs = mutableStateListOf<Tab>()
    var activeId by mutableStateOf<String?>(null)

    var editing by mutableStateOf(false)
    var typed by mutableStateOf("")
        private set
    var site by mutableStateOf<SearchSite?>(null)
        private set
    var siteOffer by mutableStateOf<SearchSite?>(null)
        private set
    var offers by mutableStateOf<List<Suggestion>>(emptyList())
        private set
    var searches by mutableStateOf<List<Suggestion>>(emptyList())
        private set
    var ending by mutableStateOf<String?>(null)
        private set

    var showingTabs by mutableStateOf(false)
    var privateView by mutableStateOf(false)
    var holding by mutableStateOf(false)
    var finding by mutableStateOf(false)
    var findQuery by mutableStateOf("")
    var findCurrentMatch by mutableIntStateOf(0)
    var findTotalMatches by mutableIntStateOf(0)

    var settings by mutableStateOf(false)
    var showingBookmarks by mutableStateOf(false)
    var bookmarkFolderId by mutableStateOf<String?>(null)
    var showingOthers by mutableStateOf(false)
    var siteSheet by mutableStateOf(false)
    var zapping by mutableStateOf<Zapping?>(null)
    var peekedVeil by mutableStateOf<String?>(null)
    var roomy by mutableStateOf(false)
    var askingCloseAll by mutableStateOf(false)
    var askingFire by mutableStateOf(false)
    var locked by mutableStateOf(false)
    var peek by mutableStateOf<PeekState?>(null)
    var swipeProgress by mutableStateOf(SwipeProgress())

    var fullscreenView by mutableStateOf<View?>(null)
        private set
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null

    var refusals by mutableIntStateOf(0)
        private set
    var toast by mutableStateOf<ToastMessage?>(null)
        private set

    val closed = mutableStateListOf<SessionEntry>()
    val history = History()
    val chrome = ChromeState()

    /** Private tab veils kept in memory only for that tab. */
    private val passingVeils = mutableMapOf<String, MutableList<Veil>>()

    // Activity callbacks (set by MainActivity)
    var onRequestFileChooser: ((ValueCallback<Array<Uri>>, Intent) -> Unit)? = null
    var onRequestBiometricUnlock: (() -> Unit)? = null
    var onFullscreenChanged: ((Boolean) -> Unit)? = null
    var onShareUrl: ((String, String?) -> Unit)? = null
    var onPrintTab: ((Tab) -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var saveJob: Job? = null
    private var toastJob: Job? = null
    private var suggestJob: Job? = null

    val active: Tab? get() = tabs.firstOrNull { it.id == activeId }
    val activeIndex: Int? get() = tabs.indexOfFirst { it.id == activeId }.takeIf { it >= 0 }
    val completed: String get() = typed + (ending ?: "")
    val pinnedCount: Int get() = tabs.count { it.pin != null }
    val looseCount: Int get() = tabs.count { it.pin == null }

    init {
        Favicons.onArrived = { key, bmp ->
            for (t in tabs) {
                if (Favicons.key(t.address) == key) t.icon = bmp
            }
        }
        Bookmarks.onChanged = { publishSync() }
        Prefs.onSettingsSynced = { publishSync() }
        restoreSession()
    }

    private fun restoreSession() {
        val saved = readSession()
        closed.clear()
        closed.addAll(readClosed())

        if (saved.tabs.isEmpty()) {
            val fresh = Tab()
            tabs.add(fresh)
            activeId = fresh.id
            editing = Prefs.welcomed
            return
        }

        val limitMs = Prefs.autoClose.intervalMs
        val now = System.currentTimeMillis()
        for (entry in saved.tabs) {
            if (limitMs != null && entry.pin == null && entry.seenMs != null && now - entry.seenMs > limitMs) {
                entry.key?.let { Snapshots.remove(it) }
                continue
            }
            val tab = Tab(key = entry.key ?: UUID.randomUUID().toString())
            tab.pin = entry.pin
            tab.pinId = entry.pinId
            tab.pinHome = entry.home
            tab.pinName = entry.pinName
            tab.seenMs = entry.seenMs ?: now
            val stateBytes = entry.stateBase64?.let { runCatching { Base64.decode(it, Base64.DEFAULT) }.getOrNull() }
            tab.restore(entry.url, entry.title, stateBytes)
            tab.icon = Favicons.cached(entry.url)
            if (tab.icon == null) Favicons.prefetch(entry.url)
            tabs.add(tab)
        }

        if (tabs.isEmpty() || saved.active < 0) {
            val fresh = Tab()
            tabs.add(fresh)
            activeId = fresh.id
            editing = Prefs.welcomed
        } else {
            val idx = saved.active.coerceIn(0, tabs.lastIndex)
            activeId = tabs[idx].id
            tabs[idx].wake(appContext) { configureWebView(tabs[idx], it) }
        }
        Snapshots.prune(tabs.map { it.key }.toSet())
    }

    fun neighbour(step: Int): Tab? {
        val here = activeIndex ?: return null
        val target = here + step
        return tabs.getOrNull(target)
    }

    fun rest() {
        active?.capture(Dusk.frameIsDark)
        remember(now = true)
    }

    // MARK: - Tabs

    fun newTab(private: Boolean = false) {
        val here = active
        if (here != null && here.isBlank && here.pin == null && here.isPrivate == private) {
            chrome.unfold()
            site = null
            updateTyped("")
            editing = true
            showingTabs = false
            return
        }
        if (!showingTabs) active?.capture(Dusk.frameIsDark)
        val tab = Tab(isPrivate = private)
        tabs.add(tab)
        activeId = tab.id
        privateView = private
        chrome.unfold()
        site = null
        updateTyped("")
        editing = true
        showingTabs = false
    }

    fun openExternal(url: String) {
        if (!url.startsWith("http://", ignoreCase = true) && !url.startsWith("https://", ignoreCase = true)) return
        settings = false
        showingBookmarks = false
        showingOthers = false
        siteSheet = false
        holding = false
        showingTabs = false
        editing = false

        val here = active
        if (here != null && here.isBlank && !here.isPrivate) {
            here.go(url, appContext) { configureWebView(here, it) }
        } else {
            active?.capture(Dusk.frameIsDark)
            val tab = Tab()
            tabs.add(tab)
            activeId = tab.id
            privateView = false
            tab.go(url, appContext) { configureWebView(tab, it) }
        }
        chrome.unfold()
        remember()
    }

    fun select(tab: Tab) {
        val fromTabs = showingTabs
        showingTabs = false
        if (tab.id == activeId) {
            tab.wake(appContext) { configureWebView(tab, it) }
            return
        }
        if (!fromTabs) active?.capture(Dusk.frameIsDark)
        stopZap()
        stopFind()
        tab.seenMs = System.currentTimeMillis()
        activeId = tab.id
        privateView = tab.isPrivate
        editing = false
        chrome.unfold()
        tab.wake(appContext) { configureWebView(tab, it) }
        remember()
    }

    fun pickBeside(tab: Tab) {
        val here = active
        if (here != null && here.isBlank && here.pin == null && here.id != tab.id) {
            editing = false
            tabs.remove(here)
            here.close()
        }
        select(tab)
    }

    fun close(tab: Tab) {
        val index = tabs.indexOfFirst { it.id == tab.id }
        if (index < 0) return

        // Pinned tab resets back to its home URL instead of disappearing.
        if (tab.pin != null) {
            val home = tab.pinHome ?: tab.address
            val letter = tab.pin
            val pinId = tab.pinId
            val pinName = tab.pinName
            tab.close()
            val fresh = Tab()
            fresh.pin = letter
            fresh.pinId = pinId
            fresh.pinHome = home
            fresh.pinName = pinName
            tabs[index] = fresh
            if (home != null) fresh.go(home, appContext) { configureWebView(fresh, it) }
            if (activeId == tab.id) activeId = fresh.id
            remember()
            return
        }

        bury(tab)
        passingVeils.remove(tab.id)
        tab.close()
        tabs.removeAt(index)

        if (tab.isPrivate && tabs.none { it.isPrivate }) {
            SearchWebView.clearPrivateProfile()
            locked = false
        }

        if (tabs.isEmpty()) {
            activeId = null
            newTab()
            remember()
            return
        }

        if (activeId == tab.id) {
            val next = tabs[index.coerceAtMost(tabs.lastIndex)]
            activeId = next.id
            next.wake(appContext) { configureWebView(next, it) }
        }
        remember()
    }

    private fun bury(tab: Tab) {
        if (tab.isPrivate) return
        val url = tab.address ?: return
        if (!url.startsWith("http", ignoreCase = true)) return
        closed.add(0, SessionEntry(url = url, title = tab.title))
        while (closed.size > 20) closed.removeAt(closed.lastIndex)
        writeClosed(closed.toList())
    }

    fun reopen(entry: SessionEntry? = null) {
        val target = entry ?: closed.firstOrNull()
        if (target == null) {
            say("Nothing to reopen")
            return
        }
        closed.removeAll { it.url == target.url && it.title == target.title }
        writeClosed(closed.toList())
        val here = active
        if (here != null && here.isBlank && !here.isPrivate) {
            here.go(target.url, appContext) { configureWebView(here, it) }
        } else {
            active?.capture(Dusk.frameIsDark)
            val tab = Tab()
            val insertAt = (activeIndex?.plus(1) ?: tabs.size).coerceAtMost(tabs.size)
            tabs.add(insertAt, tab)
            tab.go(target.url, appContext) { configureWebView(tab, it) }
            activeId = tab.id
        }
        editing = false
        showingTabs = false
        chrome.unfold()
        remember()
    }

    fun forgetClosed() {
        closed.clear()
        writeClosed(emptyList())
    }

    fun closeAll() {
        val going = tabs.filter { it.pin == null }
        going.reversed().forEach { bury(it) }
        going.forEach {
            passingVeils.remove(it.id)
            it.close()
        }
        tabs.removeAll { it.pin == null }
        SearchWebView.clearPrivateProfile()
        locked = false
        activeId = null
        newTab()
        remember()
    }

    fun canMoveTab(tab: Tab, delta: Int): Boolean {
        val siblings = tabs.filter { (it.pin != null) == (tab.pin != null) && it.isPrivate == tab.isPrivate }
        val pos = siblings.indexOfFirst { it.id == tab.id }
        return pos >= 0 && (pos + delta) in siblings.indices
    }

    fun moveTab(tab: Tab, delta: Int) {
        val siblings = tabs.filter { (it.pin != null) == (tab.pin != null) && it.isPrivate == tab.isPrivate }
        val pos = siblings.indexOfFirst { it.id == tab.id }
        val targetPos = pos + delta
        if (pos < 0 || targetPos !in siblings.indices) return
        val other = siblings[targetPos]
        val idxA = tabs.indexOfFirst { it.id == tab.id }
        val idxB = tabs.indexOfFirst { it.id == other.id }
        if (idxA < 0 || idxB < 0) return
        tabs[idxA] = other
        tabs[idxB] = tab
        remember()
    }

    /**
     * Fire button: closes every non-pinned tab, wipes history, cookies, site data, favicons,
     * and resets pins to their home URLs (matching Browser.burn in Browser.swift).
     */
    fun burn() {
        val going = tabs.filter { it.pin == null }
        going.forEach {
            passingVeils.remove(it.id)
            it.close()
        }
        tabs.removeAll { it.pin == null }
        SearchWebView.clearPrivateProfile()
        locked = false
        history.forget()
        Favicons.forgetAll()
        forgetClosed()
        clearWebsiteData()

        // Reset pinned tabs back home
        tabs.filter { it.pin != null }.toList().forEach { close(it) }
        activeId = null
        newTab()
        remember(now = true)
    }

    fun clearWebsiteData() {
        runCatching {
            CookieManager.getInstance().removeAllCookies(null)
            CookieManager.getInstance().flush()
            WebStorage.getInstance().deleteAllData()
        }
    }

    fun move(tab: Tab, before: Tab) {
        if (tab.id == before.id) return
        val from = tabs.indexOfFirst { it.id == tab.id }
        val to = tabs.indexOfFirst { it.id == before.id }
        if (from < 0 || to < 0) return
        if ((tab.pin == null) != (before.pin == null)) return
        val moved = tabs.removeAt(from)
        val insertAt = if (to > from) to else to
        tabs.add(insertAt.coerceIn(0, tabs.size), moved)
        remember()
    }

    fun pin(tab: Tab) {
        if (tab.pin != null) {
            tab.pin = null
            tab.pinId = null
            tab.pinHome = null
            tab.pinName = null
            if (tabs.none { it.pin != null }) FolderSync.pinsClearedByHand = true
            remember()
            return
        }
        FolderSync.pinsClearedByHand = false
        val host = tab.address?.let { Address.host(it) } ?: ""
        tab.pinId = UUID.randomUUID().toString()
        tab.pinHome = tab.address
        tab.pin = host.firstOrNull()?.uppercase() ?: "•"

        val here = tabs.indexOfFirst { it.id == tab.id }
        if (here >= 0) {
            val targetIdx = (pinnedCount - 1).coerceAtLeast(0)
            if (here != targetIdx) {
                val moved = tabs.removeAt(here)
                tabs.add(targetIdx.coerceAtMost(tabs.size), moved)
            }
        }
        remember()
    }

    fun openUrlInTab(url: String, private: Boolean, behind: Boolean) {
        val tab = Tab(isPrivate = private)
        val insertAt = (activeIndex?.plus(1) ?: tabs.size).coerceAtMost(tabs.size)
        tabs.add(insertAt, tab)
        tab.go(url, appContext) { configureWebView(tab, it) }
        if (behind) {
            Feel.tick()
            say("Opened behind")
        } else {
            active?.capture(Dusk.frameIsDark)
            activeId = tab.id
            privateView = private
            chrome.unfold()
        }
        remember()
    }

    fun stepTab(by: Int) {
        val here = activeIndex ?: return
        if (tabs.isEmpty()) return
        val next = (here + by + tabs.size) % tabs.size
        select(tabs[next])
    }

    fun selectTabNumber(number: Int) {
        if (tabs.isEmpty()) return
        val idx = if (number == 9) tabs.lastIndex else number - 1
        tabs.getOrNull(idx)?.let { select(it) }
    }

    // MARK: - Field, Suggestions, Site Search

    fun edit() {
        site = null
        val cur = active?.address
        val initial = if (cur != null) {
            Engine.wordsIn(cur, Prefs.customEngine) ?: Address.pretty(cur)
        } else ""
        updateTyped(initial)
        holding = false
        editing = true
    }

    fun dismissField() {
        editing = false
    }

    fun updateTyped(value: String) {
        if (site == null) {
            val ds = SiteSearch.doubleSpaced(value)
            if (ds != null) {
                val named = SiteSearch.match(ds)
                if (named != null) {
                    enterSite(named)
                    return
                }
            }
        }
        typed = value
        guess()
    }

    fun enterSite(named: SearchSite) {
        Feel.tick()
        siteOffer = null
        site = named
        typed = ""
        offers = emptyList()
        searches = emptyList()
        ending = null
    }

    fun leaveSite() {
        site = null
        guess()
    }

    fun submit() {
        val s = site
        if (s != null) {
            val words = typed.trim()
            val url = if (words.isEmpty()) s.home else s.url(words)
            if (url == null) {
                refusals++
                return
            }
            if (active == null) newTab()
            typingTab()?.let { navigateTab(it, url) }
            editing = false
            remember()
            return
        }

        val target = if (ending != null) {
            Address.destination(completed)
        } else {
            Address.destination(typed)
        }
        if (target == null) {
            refusals++
            return
        }
        if (active == null) newTab()
        typingTab()?.let { navigateTab(it, target) }
        editing = false
        remember()
    }

    private fun navigateTab(tab: Tab, url: String) {
        tab.go(url, appContext) { wv -> configureWebView(tab, wv) }
    }

    /** Never overwrite a pinned tab's address when typing a new search/URL from it. */
    private fun typingTab(): Tab? {
        val here = active ?: return null
        if (here.pin == null) return here
        here.capture(Dusk.frameIsDark)
        val fresh = Tab()
        tabs.add(fresh)
        activeId = fresh.id
        return fresh
    }

    fun takeSuggestion(offer: Suggestion) {
        if (offer.tabId != null) {
            val target = tabs.firstOrNull { it.id == offer.tabId }
            if (target != null) {
                editing = false
                val here = active
                if (here != null && here.isBlank && here.id != target.id) {
                    tabs.remove(here)
                    here.close()
                }
                select(target)
                return
            }
        }
        typingTab()?.let { navigateTab(it, offer.url) }
        editing = false
        remember()
    }

    private fun guess() {
        val words = typed.trim()
        if (words.isEmpty() || site != null) {
            offers = emptyList()
            searches = emptyList()
            ending = null
            siteOffer = null
            suggestJob?.cancel()
            return
        }

        siteOffer = SiteSearch.match(words)
        val open = openTabSuggestions(words)
        val taken = open.map { it.key }.toMutableSet()
        val marked = bookmarkSuggestions(words).filter { taken.add(it.key) }
        val places = history.suggestions(typed, limit = 4).filter { taken.add(it.key) }
        offers = (open + marked + places).take(4)
        ending = history.completion(typed, places)
        fetchEngineSuggestions(words)
    }

    private fun bookmarkSuggestions(words: String): List<Suggestion> {
        val needle = words.lowercase()
        if (needle.length < 2) return emptyList()
        return Bookmarks.flat(Bookmarks.roots).mapNotNull { mark ->
            val raw = mark.url ?: return@mapNotNull null
            val key = Address.pretty(raw).lowercase()
            val bare = if (key.startsWith("www.")) key.removePrefix("www.") else key
            if (bare.startsWith(needle) || bare.contains(".$needle") || mark.title.lowercase().contains(needle)) {
                Suggestion(bare, mark.title, raw)
            } else null
        }.take(2)
    }

    private fun openTabSuggestions(words: String): List<Suggestion> {
        val needle = words.lowercase()
        if (needle.length < 2) return emptyList()
        val isPriv = active?.isPrivate ?: false
        return tabs.mapNotNull { tab ->
            if (tab.id == activeId || tab.isPrivate != isPriv) return@mapNotNull null
            val url = tab.address ?: return@mapNotNull null
            val key = Address.pretty(url).lowercase()
            val bare = if (key.startsWith("www.")) key.removePrefix("www.") else key
            if (bare.startsWith(needle) || bare.contains(".$needle") || tab.title.lowercase().contains(needle)) {
                Suggestion(bare, tab.title, url, tabId = tab.id)
            } else null
        }.take(2)
    }

    private fun fetchEngineSuggestions(words: String) {
        suggestJob?.cancel()
        if (!Prefs.engineSuggestions || active?.isPrivate == true || Address.url(words) != null) {
            searches = emptyList()
            return
        }
        val reqUrl = Prefs.engine.suggestionsUrl(words) ?: run {
            searches = emptyList()
            return
        }
        val template = Prefs.searchTemplate
        suggestJob = Store.ioScope.launch {
            delay(120)
            val found = runCatching {
                val conn = (URL(reqUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 4000
                    readTimeout = 4000
                }
                try {
                    if (conn.responseCode in 200..299) {
                        Engine.parseSuggestions(conn.inputStream.bufferedReader().use { it.readText() })
                    } else emptyList()
                } finally {
                    conn.disconnect()
                }
            }.getOrDefault(emptyList())

            withContext(Dispatchers.Main) {
                if (typed.trim() != words) return@withContext
                searches = found.take(4).mapNotNull { phrase ->
                    Engine.url(phrase, template)?.let { url ->
                        Suggestion(key = phrase, title = "", url = url, isSearch = true)
                    }
                }
            }
        }
    }

    // MARK: - Page Menu Actions

    fun read(tab: Tab) {
        if (tab.reading) {
            tab.reading = false
            tab.reload()
            return
        }
        val wv = tab.webView ?: return
        wv.evaluateJavascript(Reader.script(appContext)) { res ->
            if (res?.trim()?.removeSurrounding("\"") == "read") {
                tab.reading = true
            } else {
                Feel.refuse()
                say("Nothing to read here")
            }
        }
    }

    fun toggleShieldForSite(tab: Tab) {
        val url = tab.address ?: return
        val host = Address.hostOrNull(url) ?: return
        val pause = !Shield.isPaused(host)
        Shield.pause(host, pause)
        say(if (pause) "Ads allowed on ${Address.host(url)}" else "Ads blocked on ${Address.host(url)}")
        armScripts(tab, url)
        tab.reload()
    }

    fun applyShieldToAllTabs() {
        for (tab in tabs) {
            val url = tab.address ?: continue
            armScripts(tab, url)
        }
    }

    fun copyAddress(tab: Tab) {
        val url = tab.address ?: return
        copyText(url)
        say("Address copied")
    }

    fun copyText(text: String) {
        val cm = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        cm.setPrimaryClip(ClipData.newPlainText("Address", text))
    }

    /**
     * Privacy-safe clipboard presence check: NEVER reads clip contents, so Android 12+
     * does NOT show "Search pasted from your clipboard" when opening the Held menu.
     */
    fun hasClipboardText(): Boolean {
        val cm = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        if (!cm.hasPrimaryClip()) return false
        val desc = cm.primaryClipDescription ?: return false
        return desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) ||
            desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_HTML) ||
            desc.hasMimeType(ClipDescription.MIMETYPE_TEXT_URILIST)
    }

    fun clipboardText(): String? {
        val cm = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return null
        val clip = cm.primaryClip ?: return null
        if (clip.itemCount == 0) return null
        return clip.getItemAt(0).coerceToText(appContext)?.toString()?.takeIf { it.isNotBlank() }
    }

    fun pasteAndGo() {
        val text = clipboardText()
        val url = text?.let { Address.destination(it) }
        if (url == null) {
            say("Nothing to paste")
            return
        }
        holding = false
        if (active == null) newTab()
        typingTab()?.let { navigateTab(it, url) }
        editing = false
        remember()
    }

    fun share(tab: Tab) {
        val url = tab.address ?: return
        onShareUrl?.invoke(url, tab.title.takeIf { it.isNotBlank() })
    }

    fun printOrPdf(tab: Tab) {
        onPrintTab?.invoke(tab)
    }

    // MARK: - Find on Page

    fun startFind() {
        holding = false
        finding = true
        findQuery = ""
        findCurrentMatch = 0
        findTotalMatches = 0
    }

    fun updateFind(query: String) {
        findQuery = query
        val wv = active?.webView ?: return
        if (query.isEmpty()) {
            wv.clearMatches()
            findCurrentMatch = 0
            findTotalMatches = 0
        } else {
            wv.findAllAsync(query)
        }
    }

    fun findNext(forward: Boolean) {
        active?.webView?.findNext(forward)
    }

    fun stopFind() {
        if (!finding) return
        finding = false
        findQuery = ""
        findCurrentMatch = 0
        findTotalMatches = 0
        active?.webView?.clearMatches()
    }

    // MARK: - Zoom & Desktop

    fun zoom(tab: Tab, step: Int) {
        val steps = Sites.zooms
        val here = steps.indexOfFirst { kotlin.math.abs(it - tab.textZoom) < 0.01 }.takeIf { it >= 0 }
            ?: steps.indexOf(1.0)
        val next = if (step == 0) 1.0 else steps[(here + step).coerceIn(0, steps.lastIndex)]
        tab.textZoom = next
        tab.webView?.applyTextZoom(next)
        if (!tab.isPrivate) {
            Sites.change(tab.address) { it.copy(zoom = if (next == 1.0) null else next) }
        }
    }

    fun toggleDesktop(tab: Tab) {
        val url = tab.address ?: return
        val on = !(Sites.prefs(url).desktop ?: false)
        Sites.change(url) { it.copy(desktop = if (on) true else null) }
        tab.webView?.applyDesktopMode(on)
        tab.reload()
    }

    // MARK: - Hide Elements (Zap)

    fun startZap(tab: Tab) {
        if (tab.address == null) return
        siteSheet = false
        holding = false
        if (peekedVeil != null) {
            peekedVeil = null
            unpeekVeil(tab)
        }
        zapping = Zapping(tabId = tab.id)
        Feel.tick()
        tab.webView?.evaluateJavascript("${Zap.pickerScript}\nwindow.__searchZap.on();", null)
    }

    fun stopZap() {
        val zap = zapping ?: return
        zapping = null
        tabs.firstOrNull { it.id == zap.tabId }?.webView
            ?.evaluateJavascript("window.__searchZap && window.__searchZap.off(true);", null)
    }

    fun zapWider() = zapCall("wider")
    fun zapNarrower() = zapCall("narrower")
    fun zapHide() = zapCall("hide")

    fun zapUndo() {
        val zap = zapping ?: return
        val last = zap.taken.lastOrNull() ?: return
        val tab = tabs.firstOrNull { it.id == zap.tabId } ?: return
        zapping = zap.copy(taken = zap.taken.dropLast(1))
        forgetVeil(last, tab)
        Feel.tick()
    }

    private fun zapCall(fn: String) {
        val zap = zapping ?: return
        tabs.firstOrNull { it.id == zap.tabId }?.webView
            ?.evaluateJavascript("window.__searchZap && window.__searchZap.$fn();", null)
    }

    internal fun onZapMessage(tab: Tab, jsonStr: String) {
        mainHandler.post {
            val zap = zapping ?: return@post
            if (zap.tabId != tab.id) return@post
            val obj = runCatching { JSONObject(jsonStr) }.getOrNull() ?: return@post
            if (obj.optBoolean("off", false)) {
                zapping = null
                return@post
            }
            val picked = obj.optJSONObject("picked")
            if (picked != null) {
                Feel.tick()
                zapping = zap.copy(
                    label = picked.optString("label").takeIf { it.isNotEmpty() },
                    note = picked.optString("note").takeIf { it.isNotEmpty() },
                    wider = picked.optBoolean("wider", false),
                    narrower = picked.optBoolean("narrower", false),
                )
                return@post
            }
            val selector = obj.optString("selector")
            if (selector.isEmpty()) return@post
            val veil = Veil(
                selector = selector,
                label = obj.optString("label").ifEmpty { selector },
                note = obj.optString("note").takeIf { it.isNotEmpty() },
            )
            zapping = zap.copy(
                label = null,
                note = null,
                wider = false,
                narrower = false,
                taken = zap.taken + selector,
            )
            if (tab.isPrivate) {
                val list = passingVeils.getOrPut(tab.id) { mutableListOf() }
                if (list.none { it.selector == selector }) list.add(veil)
            } else {
                Sites.change(tab.address) { prefs ->
                    val list = prefs.allVeils.toMutableList()
                    if (list.none { it.selector == selector }) list.add(veil)
                    prefs.withVeils(list)
                }
            }
            rehide(tab)
            armScripts(tab, tab.address)

            tab.webView?.evaluateJavascript(Zap.showsScript(selector)) { res ->
                if (res == "true") {
                    zapping = zapping?.copy(taken = zapping!!.taken.filterNot { it == selector })
                    forgetVeil(selector, tab)
                    Feel.refuse()
                    say("The page keeps that on screen. Try Wider.")
                }
            }
        }
    }

    fun veils(tab: Tab): List<Veil> =
        Sites.prefs(tab.address).allVeils + (passingVeils[tab.id] ?: emptyList())

    private fun hidingCss(tab: Tab, sparing: String? = null): String =
        veils(tab).filter { it.selector != sparing }.joinToString("\n") { Zap.rule(it.selector) }

    private fun rehide(tab: Tab) {
        tab.webView?.evaluateJavascript(Zap.sheetScript("search-hidden", hidingCss(tab)), null)
    }

    fun restoreVeil(veil: Veil, tab: Tab) {
        forgetVeil(veil.selector, tab)
        Feel.tick()
    }

    fun restoreAllVeils(tab: Tab) {
        peekedVeil = null
        passingVeils.remove(tab.id)
        Sites.change(tab.address) { it.withVeils(emptyList()) }
        unpeekVeil(tab)
        armScripts(tab, tab.address)
        Feel.tick()
    }

    private fun forgetVeil(selector: String, tab: Tab) {
        if (peekedVeil == selector) peekedVeil = null
        passingVeils[tab.id]?.removeAll { it.selector == selector }
        Sites.change(tab.address) { prefs ->
            prefs.withVeils(prefs.allVeils.filterNot { it.selector == selector })
        }
        unpeekVeil(tab)
        armScripts(tab, tab.address)
    }

    fun peekVeil(veil: Veil, tab: Tab) {
        if (peekedVeil == veil.selector) {
            peekedVeil = null
            unpeekVeil(tab)
            return
        }
        peekedVeil = veil.selector
        tab.webView?.evaluateJavascript(
            Zap.peekScript(hidingCss(tab, sparing = veil.selector), veil.selector),
            null,
        )
    }

    fun unpeekVeil(tab: Tab) {
        tab.webView?.evaluateJavascript(Zap.sheetScript("search-hidden", hidingCss(tab)) + Zap.UNPEEK, null)
    }

    // MARK: - Dusk (Dark Pages)

    fun canDusk(tab: Tab): Boolean = Dusk.active && Dusk.frameIsDark && Dusk.host(tab.address) != null

    fun setDusk(on: Boolean, tab: Tab) {
        val host = Dusk.host(tab.address) ?: return
        if (tab.isPrivate) {
            tab.webView?.evaluateJavascript(Dusk.forced(appContext, host, on), null)
        } else {
            Dusk.choose(on, host, tab.duskNative)
            redusk()
        }
    }

    fun redusk() {
        for (tab in tabs) {
            if (tab.isBlank) continue
            armScripts(tab, tab.address)
            val host = Dusk.host(tab.address)
            if (Dusk.unsure(host)) {
                duskLook(tab)
            } else {
                tab.webView?.evaluateJavascript(Dusk.update(appContext, host), null)
            }
        }
    }

    private fun duskLook(tab: Tab) {
        val wv = tab.webView ?: return
        val url = wv.url ?: return
        val host = Dusk.host(url) ?: return
        if (!Dusk.unsure(host) || tab.dusked) return
        val isDark = Dusk.look(wv) ?: return
        if (wv.url != url || !Dusk.unsure(host)) return
        tab.duskNative = isDark
        if (!tab.isPrivate) Dusk.saw(host, isDark)
        if (!isDark) {
            val script = Dusk.script(appContext, host, light = true) ?: return
            wv.evaluateJavascript(script, null)
        }
    }

    internal fun onDuskMessage(tab: Tab, jsonStr: String) {
        mainHandler.post {
            val obj = runCatching { JSONObject(jsonStr) }.getOrNull() ?: return@post
            if (obj.optBoolean("frame", false)) return@post
            val on = obj.optBoolean("on", false)
            val dark = obj.optBoolean("dark", false)
            if (obj.optBoolean("known", false)) {
                tab.duskNative = dark
                if (!tab.isPrivate) {
                    Dusk.host(tab.address)?.let { Dusk.saw(it, dark) }
                }
            }
            tab.dusked = on
            mainHandler.postDelayed({ tab.readEdge() }, 150L)
            mainHandler.postDelayed({ tab.readEdge() }, 500L)
        }
    }

    // MARK: - Peek

    private fun clearSelection(tab: Tab?) {
        tab?.webView?.evaluateJavascript("window.getSelection && window.getSelection().removeAllRanges();", null)
    }

    fun startPeek(url: String, opener: Tab?) {
        if (peek != null || zapping != null) return
        val tab = Tab(isPrivate = opener?.isPrivate ?: false)
        val wv = tab.ensureWebView(appContext) { configureWebView(tab, it, forPeek = true) }
        wv.isPeekMode = true
        wv.onPeekTap = { keepPeek(behind = false) }
        tab.go(url, appContext) { configureWebView(tab, it, forPeek = true) }
        clearSelection(opener)
        Feel.nudge()
        peek = PeekState(tab = tab, url = url)
    }

    fun keepPeek(behind: Boolean) {
        val p = peek ?: return
        val kept = p.tab
        clearSelection(active)
        kept.webView?.let { wv ->
            wv.isPeekMode = false
            wv.onPeekTap = null
            attachInteractiveCallbacks(kept, wv)
        }
        val insertAt = (activeIndex?.plus(1) ?: tabs.size).coerceAtMost(tabs.size)
        tabs.add(insertAt, kept)
        peek = null
        if (behind) {
            Feel.tick()
            say("Opened behind")
        } else {
            active?.capture(Dusk.frameIsDark)
            activeId = kept.id
            privateView = kept.isPrivate
            chrome.unfold()
        }
        remember()
    }

    fun dropPeek() {
        clearSelection(active)
        val gone = peek?.tab ?: return
        peek = null
        mainHandler.postDelayed({ gone.close() }, 300L)
    }

    // MARK: - Private Lock

    fun lockPrivateIfNeeded() {
        if (Prefs.lockPrivate && tabs.any { it.isPrivate }) {
            locked = true
        }
    }

    fun askToUnlockIfNeeded() {
        val onScreen = if (showingTabs) privateView else active?.isPrivate == true
        if (locked && onScreen) {
            onRequestBiometricUnlock?.invoke()
        }
    }

    fun unlockPrivate() {
        locked = false
    }

    // MARK: - Toast

    fun say(text: String, actionLabel: String? = null, action: (() -> Unit)? = null) {
        toastJob?.cancel()
        toast = ToastMessage(tr(text), actionLabel?.let { tr(it) }, action)
        toastJob = Store.ioScope.launch {
            delay(if (action == null) 1800L else 5000L)
            withContext(Dispatchers.Main) { toast = null }
        }
    }

    fun takeToast() {
        val t = toast ?: return
        val act = t.action ?: return
        toastJob?.cancel()
        toast = null
        act()
    }

    // MARK: - Sync

    val deviceTabs: DeviceTabs
        get() = DeviceTabs(
            name = FolderSync.deviceName,
            platform = "android",
            tabs = tabs.mapNotNull { tab ->
                if (tab.isPrivate || tab.pin != null) return@mapNotNull null
                val url = tab.address ?: return@mapNotNull null
                if (!url.startsWith("http", ignoreCase = true)) return@mapNotNull null
                DevicePage(url = url, title = tab.title)
            },
        )

    val pinDefs: List<PinDef>
        get() = tabs.mapNotNull { tab ->
            val letter = tab.pin ?: return@mapNotNull null
            if (tab.pinId == null) tab.pinId = UUID.randomUUID().toString()
            val home = tab.pinHome ?: tab.address ?: return@mapNotNull null
            PinDef(
                id = tab.pinId!!,
                letter = letter,
                home = home,
                title = tab.title,
                name = tab.pinName,
            )
        }

    fun refreshSync() {
        FolderSync.refresh(appContext) { defs -> adoptPins(defs) }
    }

    fun publishSync() {
        FolderSync.publish(appContext, deviceTabs, pinDefs)
    }

    fun adoptPins(defs: List<PinDef>, dropping: Boolean = false) {
        val kept = mutableListOf<Tab>()
        val existingPinned = tabs.filter { it.pin != null }.toMutableList()
        for (def in defs) {
            val matchIdx = existingPinned.indexOfFirst { it.pinId == def.id }
                .takeIf { it >= 0 }
                ?: existingPinned.indexOfFirst { it.pinId == null && (it.pinHome ?: it.address) == def.home }
            if (matchIdx >= 0) {
                val tab = existingPinned.removeAt(matchIdx)
                tab.pinId = def.id
                tab.pin = def.letter
                tab.pinName = def.name
                tab.pinHome = def.home
                kept.add(tab)
            } else {
                val tab = Tab()
                tab.pin = def.letter
                tab.pinId = def.id
                tab.pinName = def.name
                tab.pinHome = def.home
                tab.restore(def.home, def.title)
                tab.icon = Favicons.cached(def.home)
                if (tab.icon == null) Favicons.prefetch(def.home)
                kept.add(tab)
            }
        }
        if (dropping) {
            existingPinned.forEach { it.close() }
        } else {
            existingPinned.forEach {
                it.pin = null
                it.pinId = null
                it.pinHome = null
                it.pinName = null
            }
        }
        val loose = tabs.filter { it.pin == null && !kept.contains(it) }
        tabs.clear()
        tabs.addAll(kept)
        if (!dropping) tabs.addAll(existingPinned)
        tabs.addAll(loose)
        if (tabs.isEmpty()) {
            val fresh = Tab()
            tabs.add(fresh)
            activeId = fresh.id
        } else if (tabs.none { it.id == activeId }) {
            activeId = tabs.first().id
        }
        remember()
    }

    // MARK: - WebView Configuration & Delegates

    fun ensureActiveReady() {
        val tab = active ?: return
        if (!tab.isBlank && tab.pendingUrl != null) {
            tab.wake(appContext) { configureWebView(tab, it) }
        }
    }

    internal fun armScripts(tab: Tab, url: String?) {
        val wv = tab.webView ?: return
        val host = Address.hostOrNull(url)
        val scripts = mutableListOf<String>()
        scripts.add(LINK_CALLOUT_SCRIPT)

        if (Shield.isActiveFor(host)) {
            scripts.add(Shield.cosmeticScript())
            scripts.add(YouTubeAds.pageScript(appContext))
            scripts.add(YouTubeAds.skipperScript(appContext))
        }
        val duskHost = Dusk.host(url)
        Dusk.script(appContext, duskHost)?.let { scripts.add(it) }

        val css = hidingCss(tab)
        if (css.isNotEmpty()) {
            scripts.add(Zap.sheetScript("search-hidden", css))
        }

        wv.setDocumentStartScripts(scripts)
    }

    private fun attachInteractiveCallbacks(tab: Tab, wv: SearchWebView) {
        wv.onScrollEvent = { ev ->
            if (tab.id == activeId) chrome.follow(ev)
        }
        wv.onPullProgress = { p ->
            tab.pull = p
        }
        wv.onPullRefresh = {
            Feel.tick()
            tab.reload()
        }
        wv.onPeekLink = { link ->
            startPeek(link, tab)
        }
        wv.onSwipeProgress = { sp ->
            if (tab.id == activeId) swipeProgress = sp
        }
        wv.onSwipeNavigate = { isBack ->
            Feel.tick()
            if (isBack) tab.back() else tab.forward()
        }
    }

    internal fun configureWebView(tab: Tab, wv: SearchWebView, forPeek: Boolean = false) {
        wv.isZapActive = { zapping?.tabId == tab.id }

        wv.addJavascriptInterface(object {
            @JavascriptInterface
            fun postMessage(json: String) {
                onZapMessage(tab, json)
            }
        }, "SearchZapBridge")

        wv.addJavascriptInterface(object {
            @JavascriptInterface
            fun postMessage(json: String) {
                onDuskMessage(tab, json)
            }
        }, "SearchDuskBridge")

        wv.setFindListener { activeMatchOrdinal, numberOfMatches, _ ->
            if (tab.id == activeId) {
                findCurrentMatch = if (numberOfMatches > 0) activeMatchOrdinal + 1 else 0
                findTotalMatches = numberOfMatches
            }
        }

        if (!forPeek) {
            attachInteractiveCallbacks(tab, wv)
        }

        wv.setDownloadListener { url, userAgent, contentDisposition, mimetype, _ ->
            Downloads.start(appContext, url, userAgent, contentDisposition, mimetype) { err ->
                say(err)
            }
            if (!tab.hasCommittedPage && !tab.canGoBack && tab.pin == null) {
                close(tab)
            }
        }

        wv.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val reqUri = request.url ?: return null
                val pageUri = tab.address?.let { runCatching { Uri.parse(it) }.getOrNull() }
                if (Shield.shouldBlock(reqUri, pageUri)) {
                    return Shield.blockedResponse()
                }
                return super.shouldInterceptRequest(view, request)
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val uri = request.url ?: return false
                val scheme = uri.scheme?.lowercase() ?: return false
                if (wv.isPeekMode && request.hasGesture()) {
                    return true // links inside Peek don't navigate away; tap promotes to full tab
                }
                if (scheme !in setOf("http", "https", "about", "data", "blob", "file")) {
                    // External app links (mailto:, tel:, intent://, etc.)
                    runCatching {
                        val intent = if (scheme == "intent") {
                            Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME)
                        } else {
                            Intent(Intent.ACTION_VIEW, uri)
                        }.apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                        appContext.startActivity(intent)
                    }
                    return true
                }
                if (request.isForMainFrame) {
                    val targetUrl = uri.toString()
                    armScripts(tab, targetUrl)
                    val sitePrefs = Sites.prefs(targetUrl)
                    wv.applyDesktopMode(sitePrefs.desktop == true)
                }
                return false
            }

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                tab.loading = true
                tab.failure = null
                tab.reading = false
                if (!url.isNullOrBlank() && url != "about:blank") {
                    tab.hasCommittedPage = true
                    tab.address = url
                    tab.icon = Favicons.cached(url)
                    armScripts(tab, url)
                    val prefs = Sites.prefs(url)
                    if (!tab.isPrivate) tab.textZoom = prefs.zoom ?: 1.0
                    wv.applyTextZoom(tab.textZoom)
                }
                tab.canGoBack = view.canGoBack()
                tab.canGoForward = view.canGoForward()
                tab.duskNative = null
                remember()
            }

            override fun onPageCommitVisible(view: WebView, url: String?) {
                tab.waking = false
                if (!url.isNullOrBlank() && url != "about:blank") tab.hasCommittedPage = true
                tab.readEdge(force = false)
                val css = hidingCss(tab)
                if (css.isNotEmpty()) wv.evaluateJavascript(Zap.sheetScript("search-hidden", css), null)
                val shieldCss = Shield.cosmeticCssFor(url)
                if (shieldCss.isNotEmpty()) wv.evaluateJavascript(Zap.sheetScript("search-shield", shieldCss), null)
                mainHandler.postDelayed({ duskLook(tab) }, 350L)
            }

            override fun onPageFinished(view: WebView, url: String?) {
                tab.loading = false
                tab.waking = false
                tab.progress = 1f
                tab.canGoBack = view.canGoBack()
                tab.canGoForward = view.canGoForward()
                if (!url.isNullOrBlank() && url != "about:blank") {
                    tab.hasCommittedPage = true
                    tab.address = url
                    if (!tab.isPrivate) {
                        history.record(url, tab.title)
                    }
                    Favicons.fetch(view, url, tab.isPrivate) { bmp -> tab.icon = bmp }
                    val css = hidingCss(tab)
                    if (css.isNotEmpty()) wv.evaluateJavascript(Zap.sheetScript("search-hidden", css), null)
                    val shieldCss = Shield.cosmeticCssFor(url)
                    if (shieldCss.isNotEmpty()) wv.evaluateJavascript(Zap.sheetScript("search-shield", shieldCss), null)
                    duskLook(tab)
                    tab.readEdge(force = true)
                    if (tab.id == activeId && !showingTabs) {
                        mainHandler.postDelayed({ tab.capture(Dusk.frameIsDark) }, 250L)
                    }
                }
                remember()
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (!request.isForMainFrame) return
                val code = error.errorCode
                if (code == ERROR_UNSUPPORTED_SCHEME) return
                val failingUrl = request.url?.toString() ?: tab.address ?: return
                tab.loading = false
                tab.waking = false
                tab.failure = TabFailure(failingUrl, friendlyError(code, error.description?.toString()))
            }
        }

        wv.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, newProgress: Int) {
                tab.progress = newProgress / 100f
                if (tab.waking && newProgress >= 60) tab.waking = false
                if (newProgress >= 30) tab.readEdge(force = false)
                tab.canGoBack = view.canGoBack()
                tab.canGoForward = view.canGoForward()
            }

            override fun onReceivedTitle(view: WebView, title: String?) {
                if (!title.isNullOrBlank() && title != "about:blank") {
                    tab.title = title
                }
            }

            override fun onReceivedIcon(view: WebView, icon: Bitmap?) {
                if (icon != null && tab.icon == null) {
                    tab.icon = icon
                }
            }

            override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message?): Boolean {
                val transport = resultMsg?.obj as? WebView.WebViewTransport ?: return false
                val hitUrl = view.hitTestResult.extra
                val openerHost = Address.hostOrNull(view.url)
                if (Shield.isActiveFor(openerHost) && !isDialog && isPopUnder(hitUrl, view.url, isUserGesture)) {
                    say("Pop-up blocked", actionLabel = if (hitUrl != null) "Open" else null) {
                        if (hitUrl != null) openUrlInTab(hitUrl, private = tab.isPrivate, behind = false)
                    }
                    return false
                }
                active?.capture(Dusk.frameIsDark)
                val child = Tab(isPrivate = tab.isPrivate)
                val childWv = child.ensureWebView(appContext) { configureWebView(child, it) }
                val insertAt = (tabs.indexOfFirst { it.id == tab.id }.takeIf { it >= 0 }?.plus(1) ?: tabs.size)
                    .coerceAtMost(tabs.size)
                tabs.add(insertAt, child)
                activeId = child.id
                chrome.unfold()
                transport.webView = childWv
                resultMsg.sendToTarget()
                return true
            }

            override fun onCloseWindow(window: WebView?) {
                close(tab)
            }

            override fun onPermissionRequest(request: PermissionRequest) {
                val originUrl = request.origin?.toString()
                val prefs = Sites.prefs(originUrl)
                val resources = request.resources
                val decisions = resources.map { res ->
                    when (res) {
                        PermissionRequest.RESOURCE_VIDEO_CAPTURE -> prefs.camera ?: Choice.ASK
                        PermissionRequest.RESOURCE_AUDIO_CAPTURE -> prefs.microphone ?: Choice.ASK
                        else -> Choice.ASK
                    }
                }
                when {
                    decisions.any { it == Choice.DENY } -> request.deny()
                    decisions.all { it == Choice.ALLOW } -> request.grant(resources)
                    else -> request.grant(resources)
                }
            }

            override fun onGeolocationPermissionsShowPrompt(origin: String?, callback: GeolocationPermissions.Callback?) {
                callback?.invoke(origin, true, false)
            }

            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>,
                fileChooserParams: FileChooserParams,
            ): Boolean {
                val intent = runCatching { fileChooserParams.createIntent() }.getOrNull() ?: return false
                val handler = onRequestFileChooser ?: return false
                handler(filePathCallback, intent)
                return true
            }

            override fun onShowCustomView(view: View?, callback: CustomViewCallback?) {
                fullscreenView = view
                fullscreenCallback = callback
                onFullscreenChanged?.invoke(true)
            }

            override fun onHideCustomView() {
                fullscreenCallback?.onCustomViewHidden()
                fullscreenCallback = null
                fullscreenView = null
                onFullscreenChanged?.invoke(false)
                mainHandler.postDelayed({ tab.readEdge(force = true) }, 300L)
            }
        }
    }

    fun exitFullscreen(): Boolean {
        if (fullscreenView == null) return false
        fullscreenCallback?.onCustomViewHidden()
        fullscreenCallback = null
        fullscreenView = null
        onFullscreenChanged?.invoke(false)
        return true
    }

    private fun isPopUnder(targetUrl: String?, openerUrl: String?, isUserGesture: Boolean): Boolean {
        if (!isUserGesture) return true
        val target = targetUrl ?: return false
        val targetUri = runCatching { Uri.parse(target) }.getOrNull() ?: return false
        val openerHost = Address.hostOrNull(openerUrl) ?: return false
        val there = targetUri.host?.lowercase() ?: return false
        val path = (targetUri.path ?: "").lowercase()
        val signing = listOf("accounts.", "login.", "auth.", "appleid.", "id.", "signin.", "sso.").any { there.startsWith(it) } ||
            listOf("oauth", "authorize", "/login", "/signin", "/sso", "/auth").any { path.contains(it) } ||
            Shield.registrableSite(there) in setOf("paypal.com", "stripe.com", "apple.com", "google.com", "microsoftonline.com", "live.com")
        if (signing) return false
        val ext = path.substringAfterLast('.', "")
        if (ext in setOf("pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "rtf", "epub")) return false
        return Shield.registrableSite(openerHost) != Shield.registrableSite(there)
    }

    private fun friendlyError(code: Int, fallback: String?): String = when (code) {
        WebViewClient.ERROR_HOST_LOOKUP -> "This site can't be found. Check the address."
        WebViewClient.ERROR_TIMEOUT -> "The site took too long to answer."
        WebViewClient.ERROR_CONNECT -> "The site isn't answering."
        WebViewClient.ERROR_FAILED_SSL_HANDSHAKE -> "The site's secure connection can't be trusted."
        WebViewClient.ERROR_IO -> "You're offline."
        else -> fallback?.takeIf { it.isNotBlank() } ?: "Could not load this page."
    }

    // MARK: - Session Persistence

    fun remember(now: Boolean = false) {
        if (now) {
            saveJob?.cancel()
            writeSession(buildShape())
            publishSync()
            return
        }
        saveJob?.cancel()
        saveJob = Store.ioScope.launch {
            delay(1000L)
            val shape = withContext(Dispatchers.Main) { buildShape() }
            writeSession(shape)
            publishSync()
        }
    }

    private fun buildShape(): SessionShape {
        val kept = tabs.filter { !it.isPrivate && it.address?.startsWith("http", ignoreCase = true) == true }
        val now = System.currentTimeMillis()
        val entries = kept.map { tab ->
            val stateB64 = tab.saveStateBytes()?.let { Base64.encodeToString(it, Base64.NO_WRAP) }
            SessionEntry(
                url = tab.address!!,
                title = tab.title,
                pin = tab.pin,
                key = tab.key,
                seenMs = if (tab.id == activeId) now else tab.seenMs,
                pinId = tab.pinId,
                home = tab.pinHome,
                pinName = tab.pinName,
                stateBase64 = stateB64,
            )
        }
        val activeIdx = kept.indexOfFirst { it.id == activeId }
        return SessionShape(tabs = entries, active = activeIdx)
    }

    private fun readSession(): SessionShape {
        val file = Store.file("session.json")
        if (!file.exists()) return SessionShape()
        return runCatching { Store.json.decodeFromString<SessionShape>(file.readText()) }
            .getOrDefault(SessionShape())
    }

    private fun writeSession(shape: SessionShape) {
        val bytes = Store.json.encodeToString(shape).toByteArray(Charsets.UTF_8)
        Store.writeAtomic(Store.file("session.json"), bytes)
    }

    private fun readClosed(): List<SessionEntry> {
        val file = Store.file("closed.json")
        if (!file.exists()) return emptyList()
        return runCatching { Store.json.decodeFromString<List<SessionEntry>>(file.readText()) }
            .getOrDefault(emptyList())
    }

    private fun writeClosed(list: List<SessionEntry>) {
        Store.writeAtomicAsync(Store.file("closed.json")) {
            Store.json.encodeToString(list).toByteArray(Charsets.UTF_8)
        }
    }

    companion object {
        private val LINK_CALLOUT_SCRIPT = """
            (function () {
              var css = 'a[href] { -webkit-touch-callout: none !important; -webkit-user-select: none !important; user-select: none !important; }' +
                ' a[href*=":"]:not([href^="http:"]):not([href^="https:"]):not([href^="/"]):not([href^="."]):not([href^="#"]):not([href^="?"]) { -webkit-touch-callout: default !important; -webkit-user-select: text !important; user-select: text !important; }';
              var apply = function () {
                try {
                  var s = new CSSStyleSheet();
                  s.replaceSync(css);
                  document.adoptedStyleSheets = document.adoptedStyleSheets.concat([s]);
                } catch (e) {
                  var el = document.createElement('style');
                  el.textContent = css;
                  (document.head || document.documentElement).appendChild(el);
                }
              };
              if (document.documentElement) apply();
              else document.addEventListener('DOMContentLoaded', apply, { once: true });
            })();
        """.trimIndent()

        fun printWebView(activity: Context, tab: Tab) {
            val wv = tab.webView ?: return
            val pm = activity.getSystemService(Context.PRINT_SERVICE) as? PrintManager ?: return
            val jobName = (tab.title.ifBlank { "Page" }).replace('/', '-').take(80)
            val adapter = wv.createPrintDocumentAdapter(jobName)
            pm.print(jobName, adapter, PrintAttributes.Builder().build())
        }
    }
}
