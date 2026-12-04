package com.searchbrowser.android.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

/**
 * Hierarchical bookmark or folder matching Search's SYNC.md schema.
 */
@Serializable
data class Bookmark(
    val id: String = UUID.randomUUID().toString(),
    val title: String,
    val url: String? = null,
    val children: List<Bookmark>? = null,
) {
    val isFolder: Boolean get() = url == null
}

object Bookmarks {
    var roots by mutableStateOf<List<Bookmark>>(emptyList())
        private set

    var emptiedByHand: Boolean = false
        private set

    var onChanged: (() -> Unit)? = null

    fun init() {
        val file = Store.file("bookmarks.json")
        if (!file.exists()) return
        runCatching {
            roots = Store.json.decodeFromString<List<Bookmark>>(file.readText())
        }
    }

    fun add(url: String, title: String) {
        val label = title.ifBlank { Address.pretty(url) }
        roots = roots + Bookmark(title = label, url = url)
        emptiedByHand = false
        changed()
    }

    fun addFolder(title: String) {
        val clean = title.trim()
        if (clean.isEmpty()) return
        roots = roots + Bookmark(title = clean, url = null, children = emptyList())
        emptiedByHand = false
        changed()
    }

    fun remove(id: String) {
        roots = removing(id, roots)
        if (roots.isEmpty()) emptiedByHand = true
        changed()
    }

    fun contains(url: String?): Boolean {
        if (url == null) return false
        return flat(roots).any { it.url == url }
    }

    fun findById(id: String): Bookmark? = flat(roots).firstOrNull { it.id == id }

    fun adopt(fresh: List<Bookmark>) {
        if (fresh == roots) return
        val oldIds = flat(roots).map { it.id }.toSet()
        val newIds = flat(fresh).map { it.id }.toSet()
        if ((oldIds - newIds).isNotEmpty()) {
            val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH-mm-ss", Locale.US).format(Date())
            val backup = roots
            Store.writeAtomicAsync(Store.file("bookmarks.before-$stamp.json")) {
                Store.json.encodeToString(backup).toByteArray(Charsets.UTF_8)
            }
        }
        roots = fresh
        if (fresh.isNotEmpty()) emptiedByHand = false
        write()
    }

    private fun changed() {
        write()
        onChanged?.invoke()
    }

    private fun write() {
        val snapshot = roots
        Store.writeAtomicAsync(Store.file("bookmarks.json")) {
            Store.json.encodeToString(snapshot).toByteArray(Charsets.UTF_8)
        }
    }

    fun flat(nodes: List<Bookmark>): List<Bookmark> =
        nodes.flatMap { listOf(it) + flat(it.children ?: emptyList()) }

    private fun removing(id: String, nodes: List<Bookmark>): List<Bookmark> =
        nodes.mapNotNull { node ->
            if (node.id == id) null
            else if (node.children != null) node.copy(children = removing(id, node.children))
            else node
        }

    fun union(theirs: List<Bookmark>, ours: List<Bookmark>): List<Bookmark> {
        val known = flat(theirs)
        val ids = known.map { it.id }.toSet()
        val urls = known.mapNotNull { it.url }.toSet()
        return theirs + ours.filter { !ids.contains(it.id) && (it.url == null || !urls.contains(it.url)) }
    }
}
