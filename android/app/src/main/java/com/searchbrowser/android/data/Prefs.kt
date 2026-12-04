package com.searchbrowser.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.searchbrowser.android.design.Look
import com.searchbrowser.android.design.tr
import com.searchbrowser.android.engine.Dusk
import com.searchbrowser.android.engine.Shield

enum class AutoClose(val rawValue: String, private val englishTitle: String, val intervalMs: Long?) {
    NEVER("never", "Never", null),
    DAY("day", "After a day", 86_400_000L),
    WEEK("week", "After a week", 7L * 86_400_000L),
    MONTH("month", "After a month", 30L * 86_400_000L);

    val title: String get() = tr(englishTitle)

    companion object {
        fun fromRaw(raw: String?): AutoClose = entries.firstOrNull { it.rawValue == raw } ?: NEVER
    }
}

/**
 * All user preferences matching Search-iOS Prefs.swift with reactive Compose state.
 */
object Prefs {
    var look by mutableStateOf(Look.SYSTEM)
        private set
    var engine by mutableStateOf(Engine.STANDARD)
        private set
    var customEngine by mutableStateOf("")
        private set
    var customSuggest: String? = null
    var reloadButton by mutableStateOf(false)
        private set
    var hideBar by mutableStateOf(false)
        private set
    var swipeAnywhere by mutableStateOf(false)
        private set
    var fireButton by mutableStateOf(false)
        private set
    var startPages by mutableStateOf(false)
        private set
    var darkPages by mutableStateOf(false)
        private set
    var shield by mutableStateOf(true)
        private set
    var autoClose by mutableStateOf(AutoClose.NEVER)
        private set
    var lockPrivate by mutableStateOf(true)
        private set
    var startBookmarks by mutableStateOf(true)
        private set
    var startOften by mutableStateOf(true)
        private set
    var engineSuggestions by mutableStateOf(true)
        private set
    var sync by mutableStateOf(false)
        private set
    var syncFolderUri by mutableStateOf<String?>(null)
        private set
    var syncPins by mutableStateOf(true)
        private set
    var syncSpace by mutableStateOf<String?>(null)
        private set
    var tabCards by mutableStateOf(true)
        private set
    var tabDeck by mutableStateOf(false)
        private set
    var sidebar by mutableStateOf(true)
        private set
    var welcomed by mutableStateOf(false)
        private set

    val searchTemplate: String get() = engine.template(customEngine)

    var onSettingsSynced: (() -> Unit)? = null

    fun init() {
        val p = Store.prefs
        look = Look.fromRaw(p.getString("look", null))
        engine = Engine.fromRaw(p.getString("search.engine", null))
        customEngine = p.getString("search.custom", "") ?: ""
        customSuggest = p.getString("search.custom.suggest", null)
        shield = Shield.enabled
        autoClose = AutoClose.fromRaw(p.getString("tabs.autoclose", null))
        lockPrivate = p.getBoolean("private.lock", true)
        startBookmarks = p.getBoolean("start.bookmarks", true)
        reloadButton = p.getBoolean("pill.reload", false)
        hideBar = p.getBoolean("pill.hide", false)
        darkPages = Dusk.on
        swipeAnywhere = p.getBoolean("nav.swipe", false)
        fireButton = p.getBoolean("fire", false)
        startPages = p.getBoolean("start.pages", false)
        startOften = p.getBoolean("start.often", true)
        engineSuggestions = p.getBoolean("search.suggest", true)
        welcomed = p.getBoolean("welcomed", false)
        sync = p.getBoolean("sync", false)
        syncFolderUri = p.getString("sync.folderUri", null)
        syncSpace = p.getString("sync.space", null)
        syncPins = p.getBoolean("sync.pins", true)
        tabCards = p.getBoolean("tabs.cards", true)
        tabDeck = p.getBoolean("tabs.deck", false)
        sidebar = p.getBoolean("sidebar", true)
    }

    fun updateLook(value: Look) {
        look = value
        Store.prefs.edit().putString("look", value.rawValue).apply()
        onSettingsSynced?.invoke()
    }

    fun updateEngine(value: Engine) {
        engine = value
        Store.prefs.edit().putString("search.engine", value.rawValue).apply()
        onSettingsSynced?.invoke()
    }

    fun updateCustomEngine(value: String) {
        customEngine = value
        Store.prefs.edit().putString("search.custom", value).apply()
        onSettingsSynced?.invoke()
    }

    fun updateCustomSuggest(value: String?) {
        customSuggest = value
        Store.prefs.edit().putString("search.custom.suggest", value).apply()
    }

    fun updateReloadButton(value: Boolean) {
        reloadButton = value
        Store.prefs.edit().putBoolean("pill.reload", value).apply()
    }

    fun updateHideBar(value: Boolean) {
        hideBar = value
        Store.prefs.edit().putBoolean("pill.hide", value).apply()
    }

    fun updateSwipeAnywhere(value: Boolean) {
        swipeAnywhere = value
        Store.prefs.edit().putBoolean("nav.swipe", value).apply()
    }

    fun updateFireButton(value: Boolean) {
        fireButton = value
        Store.prefs.edit().putBoolean("fire", value).apply()
    }

    fun updateStartPages(value: Boolean) {
        startPages = value
        Store.prefs.edit().putBoolean("start.pages", value).apply()
    }

    fun updateDarkPages(value: Boolean) {
        darkPages = value
        Dusk.on = value
    }

    fun updateShield(value: Boolean) {
        shield = value
        Shield.enabled = value
    }

    fun updateAutoClose(value: AutoClose) {
        autoClose = value
        Store.prefs.edit().putString("tabs.autoclose", value.rawValue).apply()
    }

    fun updateLockPrivate(value: Boolean) {
        lockPrivate = value
        Store.prefs.edit().putBoolean("private.lock", value).apply()
    }

    fun updateStartBookmarks(value: Boolean) {
        startBookmarks = value
        Store.prefs.edit().putBoolean("start.bookmarks", value).apply()
    }

    fun updateStartOften(value: Boolean) {
        startOften = value
        Store.prefs.edit().putBoolean("start.often", value).apply()
    }

    fun updateEngineSuggestions(value: Boolean) {
        engineSuggestions = value
        Store.prefs.edit().putBoolean("search.suggest", value).apply()
    }

    fun updateSync(value: Boolean) {
        sync = value
        Store.prefs.edit().putBoolean("sync", value).apply()
    }

    fun updateSyncFolderUri(value: String?) {
        syncFolderUri = value
        Store.prefs.edit().putString("sync.folderUri", value).apply()
    }

    fun updateSyncPins(value: Boolean) {
        syncPins = value
        Store.prefs.edit().putBoolean("sync.pins", value).apply()
    }

    fun updateSyncSpace(value: String?) {
        syncSpace = value
        Store.prefs.edit().putString("sync.space", value).apply()
    }

    fun updateTabCards(value: Boolean) {
        tabCards = value
        Store.prefs.edit().putBoolean("tabs.cards", value).apply()
    }

    fun updateTabDeck(value: Boolean) {
        tabDeck = value
        Store.prefs.edit().putBoolean("tabs.deck", value).apply()
    }

    fun updateSidebar(value: Boolean) {
        sidebar = value
        Store.prefs.edit().putBoolean("sidebar", value).apply()
    }

    fun updateWelcomed(value: Boolean) {
        welcomed = value
        Store.prefs.edit().putBoolean("welcomed", value).apply()
    }

    val shared: SharedSettings
        get() = SharedSettings(
            engine = engine.rawValue,
            custom = customEngine,
            suggest = customSuggest,
            look = look.rawValue,
        )

    fun adopt(settings: SharedSettings) {
        settings.engine?.let { raw ->
            val e = Engine.entries.firstOrNull { it.rawValue == raw }
            if (e != null && e != engine) {
                engine = e
                Store.prefs.edit().putString("search.engine", e.rawValue).apply()
            }
        }
        settings.custom?.let { c ->
            if (c != customEngine) {
                customEngine = c
                Store.prefs.edit().putString("search.custom", c).apply()
            }
        }
        settings.suggest?.let { updateCustomSuggest(it) }
        settings.look?.let { raw ->
            val l = Look.entries.firstOrNull { it.rawValue == raw }
            if (l != null && l != look) {
                look = l
                Store.prefs.edit().putString("look", l.rawValue).apply()
            }
        }
    }
}
