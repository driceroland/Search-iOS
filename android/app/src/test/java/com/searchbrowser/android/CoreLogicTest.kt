package com.searchbrowser.android

import com.searchbrowser.android.browser.Tab
import com.searchbrowser.android.data.Address
import com.searchbrowser.android.data.Bookmark
import com.searchbrowser.android.data.Bookmarks
import com.searchbrowser.android.data.Engine
import com.searchbrowser.android.data.SitePrefs
import com.searchbrowser.android.data.SiteSearch
import com.searchbrowser.android.data.Sites
import com.searchbrowser.android.data.Veil
import com.searchbrowser.android.design.Strings
import com.searchbrowser.android.engine.Shield
import com.searchbrowser.android.ui.balancedPinRows
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CoreLogicTest {

    @Test
    fun addressParsesUrlsAndSearches() {
        assertEquals("https://example.com", Address.url("example.com"))
        assertEquals("https://news.ycombinator.com/item?id=1", Address.url("news.ycombinator.com/item?id=1"))
        assertEquals("http://localhost:3000", Address.url("localhost:3000"))
        assertEquals("http://192.168.1.5/admin", Address.url("192.168.1.5/admin"))
        assertEquals("https://github.com/driceroland/Search-iOS", Address.url("https://github.com/driceroland/Search-iOS"))
        assertNull(Address.url("hello world"))
        assertNull(Address.url("user@example.com"))
        assertNull(Address.url("javascript:alert(1)"))
        assertNull(Address.url("data:text/html,hi"))
        assertEquals("github.com/driceroland/Search-iOS", Address.pretty("https://www.github.com/driceroland/Search-iOS"))
        assertEquals("github.com", Address.host("https://www.github.com/driceroland/Search-iOS"))
        assertEquals("example.com", Address.host("https://EXAMPLE.COM/"))
    }

    @Test
    fun engineTemplatesSuggestionsAndQueryExtraction() {
        assertTrue(Engine.accepts("https://kagi.com/search?q=%s"))
        assertFalse(Engine.accepts("https://kagi.com/search"))
        assertFalse(Engine.accepts("ftp://example.com/?q=%s"))
        assertEquals(
            "https://www.google.com/search?q=kotlin%20compose",
            Engine.url("kotlin compose", Engine.GOOGLE.template("")),
        )
        val openSearch = Engine.parseSuggestions("""["kot",["kotlin","kotlin coroutines"]]""")
        assertEquals(listOf("kotlin", "kotlin coroutines"), openSearch)
        val qwant = Engine.parseSuggestions("""{"data":{"items":[{"value":"search browser"}]}}""")
        assertEquals(listOf("search browser"), qwant)

        // Query extraction for search refinement across engines & country domains
        assertEquals("kotlin compose", Engine.wordsIn("https://www.google.com/search?q=kotlin+compose", ""))
        assertEquals("bonjour", Engine.wordsIn("https://www.google.fr/search?q=bonjour", ""))
        assertEquals("android browser", Engine.wordsIn("https://duckduckgo.com/?q=android+browser", ""))
        assertEquals("rust", Engine.wordsIn("https://kagi.com/search?q=rust", ""))
        assertEquals("custom query", Engine.wordsIn("https://search.example.org/?term=custom+query", "https://search.example.org/?term=%s"))
        assertNull(Engine.wordsIn("https://en.wikipedia.org/wiki/Smartphone", ""))
    }

    @Test
    fun siteSearchMatchingAndDoubleSpace() {
        assertEquals("YouTube", SiteSearch.match("yt")?.name)
        assertEquals("Reddit", SiteSearch.match("red")?.name)
        assertEquals("GitHub", SiteSearch.match("gh")?.name)
        assertEquals("Google", SiteSearch.match("goo")?.name)
        assertEquals("Google Maps", SiteSearch.match("google m")?.name)
        assertEquals("Wikipedia", SiteSearch.match("wiki")?.name)
        assertNull(SiteSearch.match("a"))

        assertEquals("reddit", SiteSearch.doubleSpaced("reddit  "))
        assertEquals("reddit", SiteSearch.doubleSpaced("reddit. "))
        assertNull(SiteSearch.doubleSpaced("reddit "))
    }

    @Test
    fun shieldBlockingRulesAndYoutubeParity() {
        assertEquals("example.com", Shield.registrableSite("sub.example.com"))
        assertEquals("bbc.co.uk", Shield.registrableSite("news.bbc.co.uk"))
        assertEquals("localhost", Shield.registrableSite("localhost"))

        // Third-party ad & tracker domains blocked
        assertTrue(Shield.shouldBlock("pagead2.googlesyndication.com", "/pagead/js/adsbygoogle.js", "", "news.ycombinator.com"))
        assertTrue(Shield.shouldBlock("www.google-analytics.com", "/g/collect", "", "example.com"))
        assertTrue(Shield.shouldBlock("cdn.taboola.com", "/libtrc/loader.js", "", "cnn.com"))

        // First-party assets allowed
        assertFalse(Shield.shouldBlock("cdn.example.com", "/app.js", "", "www.example.com"))
        assertFalse(Shield.shouldBlock("en.wikipedia.org", "/wiki/Smartphone", "", "en.wikipedia.org"))

        // YouTube first-party ad endpoints & IMA SDK blocked
        assertTrue(Shield.shouldBlock("www.youtube.com", "/api/stats/ads", "", "www.youtube.com"))
        assertTrue(Shield.shouldBlock("m.youtube.com", "/youtubei/v1/player/ad_break", "", "m.youtube.com"))
        assertTrue(Shield.shouldBlock("www.youtube.com", "/api/stats/qoe", "docid=1&adformat=15", "www.youtube.com"))
        assertFalse(Shield.shouldBlock("www.youtube.com", "/api/stats/qoe", "docid=1", "www.youtube.com"))
        assertTrue(Shield.shouldBlock("imasdk.googleapis.com", "/js/sdkloader/ima3.js", "", "m.youtube.com"))

        // YouTube ad_status.js explicitly allowed on YouTube (anti-adblock probe)
        assertFalse(Shield.shouldBlock("static.doubleclick.net", "/instream/ad_status.js", "", "www.youtube.com"))
        // Still blocked on non-YouTube pages
        assertTrue(Shield.shouldBlock("static.doubleclick.net", "/instream/ad_status.js", "", "example.com"))
    }

    @Test
    fun sitesKeyNormalizationAndPrefsEmptiness() {
        assertEquals("example.com", Sites.key("https://www.example.com/page"))
        assertEquals("news.ycombinator.com", Sites.key("https://NEWS.YCOMBINATOR.COM/"))
        assertNull(Sites.key(null))

        val empty = SitePrefs()
        assertTrue(empty.isEmpty)
        val withVeil = empty.withVeils(listOf(Veil(".banner", "Banner")))
        assertFalse(withVeil.isEmpty)
        assertTrue(withVeil.withVeils(emptyList()).isEmpty)
    }

    @Test
    fun tabParseCssColorHandlesRgbRgbaAndTransparency() {
        assertEquals(0xFFFFFFFF.toInt(), Tab.parseCssColor("rgb(255, 255, 255)"))
        assertEquals(0xFF141414.toInt(), Tab.parseCssColor("rgba(20, 20, 20, 1)"))
        assertEquals(0xFF0A84FF.toInt(), Tab.parseCssColor("rgba(10, 132, 255, 0.9)"))
        assertNull(Tab.parseCssColor("rgba(0, 0, 0, 0)"))
        assertNull(Tab.parseCssColor("rgba(255, 255, 255, 0.4)"))
        assertNull(Tab.parseCssColor(""))
        assertNull(Tab.parseCssColor("null"))
    }

    @Test
    fun balancedPinRowsFollowsSearchRule() {
        fun make(n: Int) = List(n) { Tab() }
        assertEquals(listOf(1), balancedPinRows(make(1)).map { it.size })
        assertEquals(listOf(4), balancedPinRows(make(4)).map { it.size })
        assertEquals(listOf(3, 2), balancedPinRows(make(5)).map { it.size })
        assertEquals(listOf(3, 3), balancedPinRows(make(6)).map { it.size })
        assertEquals(listOf(4, 3), balancedPinRows(make(7)).map { it.size })
        assertEquals(listOf(4, 4), balancedPinRows(make(8)).map { it.size })
    }

    @Test
    fun bookmarksUnionDeduplicatesByIdAndUrl() {
        val a = Bookmark(id = "1", title = "Example", url = "https://example.com")
        val b = Bookmark(id = "2", title = "Example Dup", url = "https://example.com")
        val c = Bookmark(id = "3", title = "Kotlin", url = "https://kotlinlang.org")
        val merged = Bookmarks.union(listOf(a), listOf(b, c))
        assertEquals(2, merged.size)
        assertEquals("1", merged[0].id)
        assertEquals("3", merged[1].id)
        assertNotNull(merged[1].url)
    }

    @Test
    fun frenchLocalizationMatchesSearchIos() {
        val fr = Locale.FRENCH
        val en = Locale.ENGLISH
        assertEquals("Favoris", Strings.tr("Bookmarks", locale = fr))
        assertEquals("Bookmarks", Strings.tr("Bookmarks", locale = en))
        assertEquals("Nouvel onglet privé", Strings.tr("New Private Tab", locale = fr))
        assertEquals("Fermer 3 onglets", Strings.tr("Close %d Tabs", 3, locale = fr))
        assertEquals("Rechercher sur YouTube", Strings.tr("Search %s", "YouTube", locale = fr))
        assertEquals("Bloquer pubs et traqueurs", Strings.tr("Block ads and trackers", locale = fr))
        assertEquals("Sombre", Strings.tr("Dark", locale = fr))
    }
}
