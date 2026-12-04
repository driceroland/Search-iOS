package com.searchbrowser.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlin.math.exp
import kotlin.math.max

data class Suggestion(
    val key: String,
    val title: String,
    val url: String,
    val tabId: String? = null,
    val isSearch: Boolean = false,
) {
    val id: String get() = (if (tabId != null) "tab:" else if (isSearch) "search:" else "") + key
}

@Serializable
data class Visit(
    val url: String,
    val key: String,
    var title: String,
    var count: Int,
    var lastMs: Long,
)

/**
 * Frecency-ranked browsing history matching History.swift.
 */
class History {
    private val visits = LinkedHashMap<String, Visit>()
    private var saveJob: Job? = null

    var revision by mutableIntStateOf(0)
        private set

    init {
        load()
    }

    fun record(url: String, title: String) {
        if (!url.startsWith("http://", ignoreCase = true) && !url.startsWith("https://", ignoreCase = true)) return
        val key = Address.pretty(url).lowercase()
        if (key.isEmpty()) return
        val now = System.currentTimeMillis()

        // Visiting a deep page also counts as visiting the root site.
        val host = Address.hostOrNull(url)
        if (host != null && key.contains('/')) {
            val root = if (host.startsWith("www.")) host.removePrefix("www.") else host
            val home = visits[root] ?: Visit("https://$root/", root, "", 0, now)
            home.count += 1
            home.lastMs = now
            visits[root] = home
        }

        val existing = visits[key]
        if (existing != null) {
            existing.count += 1
            existing.lastMs = now
            if (title.isNotEmpty()) existing.title = title
        } else {
            visits[key] = Visit(url, key, title, 1, now)
        }
        revision++
        scheduleSave()
    }

    fun suggestions(typed: String, limit: Int = 3): List<Suggestion> {
        val needle = strip(typed)
        if (needle.isEmpty()) return emptyList()
        val now = System.currentTimeMillis()
        return visits.values
            .mapNotNull { visit ->
                val r = rank(visit.key, needle) ?: return@mapNotNull null
                val front = if (visit.key.contains('/')) 0.0 else 1.5
                Suggestion(visit.key, visit.title, visit.url) to (r + frecency(visit, now) + front)
            }
            .sortedWith(compareByDescending<Pair<Suggestion, Double>> { it.second }.thenBy { it.first.key.length })
            .take(limit)
            .map { it.first }
    }

    fun completion(typed: String, options: List<Suggestion>): String? {
        val lower = typed.lowercase()
        if (lower.isEmpty()) return null
        val single = lower.length == 1
        val candidates = if (single) options.take(1) else options
        val hit = candidates.firstOrNull { it.key.startsWith(lower) } ?: return null
        val rest = hit.key.drop(lower.length)
        if (single && (hit.key.contains('/') || Address.url(typed + rest) == null)) return null
        return rest.ifEmpty { null }
    }

    fun top(limit: Int): List<Suggestion> {
        val now = System.currentTimeMillis()
        return visits.values
            .filter { !it.key.contains('/') }
            .sortedByDescending { frecency(it, now) }
            .take(limit)
            .map { Suggestion(it.key, it.title, it.url) }
    }

    fun removeSite(key: String) {
        val iter = visits.entries.iterator()
        while (iter.hasNext()) {
            val k = iter.next().key
            if (k == key || k.startsWith("$key/")) iter.remove()
        }
        revision++
        scheduleSave()
    }

    fun forget() {
        visits.clear()
        revision++
        scheduleSave()
    }

    fun forgetSince(sinceMs: Long) {
        val iter = visits.entries.iterator()
        while (iter.hasNext()) {
            if (iter.next().value.lastMs >= sinceMs) iter.remove()
        }
        revision++
        scheduleSave()
    }

    private fun rank(key: String, needle: String): Double? {
        if (key.startsWith(needle)) return 6.0
        val host = key.substringBefore('/')
        val dot = host.indexOf('.')
        if (dot >= 0 && host.substring(dot + 1).startsWith(needle)) return 3.0
        if (needle.length >= 2 && host.contains(needle)) return 2.0
        return null
    }

    private fun frecency(visit: Visit, nowMs: Long): Double {
        val days = max(0.0, (nowMs - visit.lastMs) / 86_400_000.0)
        return visit.count.toDouble() * exp(-days / 30.0)
    }

    private fun strip(typed: String): String {
        var text = typed.trim().lowercase()
        if (text.startsWith("https://")) text = text.removePrefix("https://")
        else if (text.startsWith("http://")) text = text.removePrefix("http://")
        if (text.startsWith("www.")) text = text.removePrefix("www.")
        return text
    }

    private fun load() {
        val file = Store.file("history.json")
        if (!file.exists()) return
        runCatching {
            val list = Store.json.decodeFromString<List<Visit>>(file.readText())
            list.forEach { visits[it.key] = it }
        }
    }

    private fun scheduleSave() {
        saveJob?.cancel()
        saveJob = Store.ioScope.launch {
            delay(1500)
            val now = System.currentTimeMillis()
            val snapshot = visits.values
                .sortedByDescending { frecency(it, now) }
                .take(1000)
            val bytes = Store.json.encodeToString(snapshot).toByteArray(Charsets.UTF_8)
            Store.writeAtomic(Store.file("history.json"), bytes)
        }
    }
}
