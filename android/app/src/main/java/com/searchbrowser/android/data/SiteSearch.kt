package com.searchbrowser.android.data

import java.util.Locale

data class SearchSite(
    val name: String,
    val host: String,
    val template: String,
    val aliases: List<String> = emptyList(),
) {
    val id: String get() = host

    fun url(words: String): String? = Engine.url(words, template)

    val home: String
        get() {
            val first = host.substringBefore('/')
            val prefixed = if (first.count { it == '.' } == 1) "www.$first" else first
            return "https://$prefixed"
        }
}

/**
 * Exact port of SiteSearch.swift: 16 built-in site searches activated by tap
 * or double-space after typing the site name or alias (e.g. "yt  ", "red  ", "gh  ").
 */
object SiteSearch {
    private val language: String
        get() {
            val code = Locale.getDefault().language.lowercase()
            return if (code.length in 2..3 && code.all { it.isLetter() }) code else "en"
        }

    private val amazonHost: String
        get() = when (Locale.getDefault().country.uppercase()) {
            "FR" -> "amazon.fr"
            "DE", "AT" -> "amazon.de"
            "GB", "IE" -> "amazon.co.uk"
            "IT" -> "amazon.it"
            "ES" -> "amazon.es"
            "NL" -> "amazon.nl"
            "BE" -> "amazon.com.be"
            "JP" -> "amazon.co.jp"
            "CA" -> "amazon.ca"
            "AU" -> "amazon.com.au"
            "IN" -> "amazon.in"
            "BR" -> "amazon.com.br"
            "MX" -> "amazon.com.mx"
            else -> "amazon.com"
        }

    val builtIn: List<SearchSite> by lazy {
        val lang = language
        val amz = amazonHost
        listOf(
            SearchSite("Google", "google.com", "https://www.google.com/search?q=%s"),
            SearchSite("Reddit", "reddit.com", "https://www.reddit.com/search/?q=%s"),
            SearchSite("YouTube", "youtube.com", "https://www.youtube.com/results?search_query=%s", listOf("yt")),
            SearchSite("X", "x.com", "https://x.com/search?q=%s", listOf("twitter")),
            SearchSite("ChatGPT", "chatgpt.com", "https://chatgpt.com/?q=%s", listOf("gpt", "openai")),
            SearchSite("Claude", "claude.ai", "https://claude.ai/new?q=%s"),
            SearchSite("Perplexity", "perplexity.ai", "https://www.perplexity.ai/search?q=%s"),
            SearchSite("Wikipedia", "wikipedia.org", "https://$lang.wikipedia.org/w/index.php?search=%s", listOf("wiki")),
            SearchSite("GitHub", "github.com", "https://github.com/search?q=%s", listOf("gh")),
            SearchSite("Stack Overflow", "stackoverflow.com", "https://stackoverflow.com/search?q=%s", listOf("so")),
            SearchSite("MDN", "developer.mozilla.org", "https://developer.mozilla.org/search?q=%s"),
            SearchSite("Amazon", amz, "https://www.$amz/s?k=%s"),
            SearchSite("Google Maps", "google.com/maps", "https://www.google.com/maps/search/%s", listOf("maps")),
            SearchSite("IMDb", "imdb.com", "https://www.imdb.com/find/?q=%s"),
            SearchSite("Spotify", "open.spotify.com", "https://open.spotify.com/search/%s"),
            SearchSite(
                "Figma Community",
                "figma.com/community",
                "https://www.figma.com/community/search?resource_type=mixed&sort_by=relevancy&query=%s"
            ),
        )
    }

    fun match(typed: String): SearchSite? {
        val word = typed.lowercase().trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
        if (word.length < 2 || word.contains('/')) return null
        val spaced = word.contains(' ')

        fun names(site: SearchSite): List<String> = if (spaced) {
            if (site.name.contains(' ')) listOf(site.name.lowercase()) else emptyList()
        } else {
            listOf(site.name.lowercase().replace(" ", ""), site.host) + site.aliases
        }

        var bestSite: SearchSite? = null
        var bestLength = Int.MAX_VALUE
        var bestWhole = false

        for (site in builtIn) {
            val fits = names(site).filter { it.startsWith(word) }
            val minLen = fits.minOfOrNull { it.length } ?: continue
            val whole = fits.contains(word)
            if (bestSite != null) {
                if (bestWhole && !whole) continue
                if (bestWhole == whole && bestLength <= minLen) continue
            }
            bestSite = site
            bestLength = minLen
            bestWhole = whole
        }
        return bestSite
    }

    /** Matches "reddit  " or keyboard auto-period "reddit. ". */
    fun doubleSpaced(typed: String): String? {
        if (!typed.endsWith("  ") && !typed.endsWith(". ")) return null
        val words = typed.dropLast(2)
        if (words.isEmpty() || words.endsWith(' ') || words.endsWith('.')) return null
        return words
    }
}
