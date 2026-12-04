package com.searchbrowser.android.data

import java.net.URI

/**
 * Exact port of Address.swift: distinguishes URLs from search queries,
 * normalizes hosts, and formats clean display strings.
 */
object Address {
    private val allowedSchemes = setOf("http", "https", "file", "about", "data")

    fun url(typed: String): String? {
        val text = typed.trim()
        if (text.isEmpty() || text.contains(' ')) return null

        val split = text.indexOf("://")
        if (split >= 0) {
            val scheme = text.substring(0, split).lowercase()
            if (scheme !in allowedSchemes) return null
            return text
        }

        val headEnd = text.indexOfAny(charArrayOf('/', '?', '#')).let { if (it < 0) text.length else it }
        val head = text.substring(0, headEnd)
        if (head.contains('@')) return null
        val host = head.substringBefore(':')
        if (!looksLikeHost(host)) return null

        val local = host.equals("localhost", ignoreCase = true) || host.startsWith("192.168.") || host.startsWith("10.")
        return (if (local) "http://" else "https://") + text
    }

    internal fun looksLikeHost(host: String): Boolean {
        if (host.equals("localhost", ignoreCase = true)) return true
        val labels = host.split('.')
        if (labels.size == 4 && labels.all { it.toIntOrNull()?.let { n -> n in 0..255 } == true }) {
            return true
        }
        if (labels.size < 2) return false
        val validLabels = labels.all { label ->
            label.isNotEmpty() &&
                !label.startsWith('-') &&
                !label.endsWith('-') &&
                label.all { it.isLetterOrDigit() || it == '-' }
        }
        if (!validLabels) return false
        val tld = labels.last()
        return tld.length >= 2 && tld.all { it.isLetter() }
    }

    fun pretty(urlString: String): String {
        val uri = runCatching { URI(urlString) }.getOrNull() ?: return urlString
        val host = uri.host?.lowercase() ?: return urlString
        val bare = if (host.startsWith("www.")) host.substring(4) else host
        val path = uri.path ?: ""
        return if (path.isEmpty() || path == "/") bare else bare + path
    }

    /** Just the site domain (without www.): what the Pill shows. */
    fun host(urlString: String): String {
        val uri = runCatching { URI(urlString) }.getOrNull() ?: return urlString
        val host = uri.host?.lowercase() ?: return urlString
        return if (host.startsWith("www.")) host.substring(4) else host
    }

    fun hostOrNull(urlString: String?): String? {
        if (urlString.isNullOrBlank()) return null
        val uri = runCatching { URI(urlString) }.getOrNull() ?: return null
        return uri.host?.lowercase()?.takeIf { it.isNotEmpty() }
    }

    fun destination(typed: String, searchTemplate: String = Prefs.searchTemplate): String? {
        url(typed)?.let { return it }
        return Engine.url(typed, searchTemplate)
    }
}
