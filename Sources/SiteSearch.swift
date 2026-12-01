import Foundation

// Search a site from the field, as on the Mac and in Arc: type the start of a
// site's name ("red", "yout", "wiki") and the first suggestion is "Search
// Reddit"; a tap on it, or two spaces after the name, puts the site in the
// field as a small chip, and what is typed after it goes to that site's own
// search. The list is the Mac's built-in one (SiteSearch.swift there),
// checked by hand on 28 Sep 2026. Nothing is learned from the sites visited
// on the iPhone.

struct SearchSite: Identifiable, Equatable {
    var id: String { host }
    let name: String
    /// The site, without its www.
    let host: String
    /// Where the words go: https, %s once.
    let template: String
    /// Other beginnings that name it: "yt" for YouTube.
    var aliases: [String] = []

    func url(for words: String) -> URL? { Engine.url(for: words, template: template) }

    /// The site itself, for Go with nothing typed after its chip.
    var home: URL? {
        let first = host.split(separator: "/").first.map(String.init) ?? host
        return URL(string: "https://" + (first.split(separator: ".").count == 2 ? "www." + first : first))
    }
}

enum SiteSearch {
    static let builtIn: [SearchSite] = [
        SearchSite(name: "Google", host: "google.com", template: "https://www.google.com/search?q=%s"),
        SearchSite(name: "Reddit", host: "reddit.com", template: "https://www.reddit.com/search/?q=%s"),
        SearchSite(name: "YouTube", host: "youtube.com", template: "https://www.youtube.com/results?search_query=%s", aliases: ["yt"]),
        SearchSite(name: "X", host: "x.com", template: "https://x.com/search?q=%s", aliases: ["twitter"]),
        SearchSite(name: "ChatGPT", host: "chatgpt.com", template: "https://chatgpt.com/?q=%s", aliases: ["gpt", "openai"]),
        SearchSite(name: "Claude", host: "claude.ai", template: "https://claude.ai/new?q=%s"),
        SearchSite(name: "Perplexity", host: "perplexity.ai", template: "https://www.perplexity.ai/search?q=%s"),
        SearchSite(name: "Wikipedia", host: "wikipedia.org",
                   template: "https://\(language).wikipedia.org/w/index.php?search=%s", aliases: ["wiki"]),
        SearchSite(name: "GitHub", host: "github.com", template: "https://github.com/search?q=%s", aliases: ["gh"]),
        SearchSite(name: "Stack Overflow", host: "stackoverflow.com", template: "https://stackoverflow.com/search?q=%s", aliases: ["so"]),
        SearchSite(name: "MDN", host: "developer.mozilla.org", template: "https://developer.mozilla.org/search?q=%s"),
        SearchSite(name: "Amazon", host: amazon, template: "https://www.\(amazon)/s?k=%s"),
        SearchSite(name: "Google Maps", host: "google.com/maps", template: "https://www.google.com/maps/search/%s", aliases: ["maps"]),
        SearchSite(name: "IMDb", host: "imdb.com", template: "https://www.imdb.com/find/?q=%s"),
        SearchSite(name: "Spotify", host: "open.spotify.com", template: "https://open.spotify.com/search/%s"),
        SearchSite(name: "Figma Community", host: "figma.com/community",
                   template: "https://www.figma.com/community/search?resource_type=mixed&sort_by=relevancy&query=%s"),
    ]

    /// Wikipedia in the iPhone's first language.
    private static var language: String {
        let code = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
        return code.allSatisfy(\.isLetter) && code.count <= 3 ? code : "en"
    }

    /// Amazon's own shop for the iPhone's region.
    private static var amazon: String {
        switch Locale.current.region?.identifier {
        case "FR": "amazon.fr"
        case "DE", "AT": "amazon.de"
        case "GB", "IE": "amazon.co.uk"
        case "IT": "amazon.it"
        case "ES": "amazon.es"
        case "NL": "amazon.nl"
        case "BE": "amazon.com.be"
        case "JP": "amazon.co.jp"
        case "CA": "amazon.ca"
        case "AU": "amazon.com.au"
        case "IN": "amazon.in"
        case "BR": "amazon.com.br"
        case "MX": "amazon.com.mx"
        default: "amazon.com"
        }
    }

    /// The site the words typed so far begin the name of, two letters at
    /// least, by the start of its name, its address or another of its names.
    /// Words with a space name only a site whose name has one ("google m" is
    /// Google Maps). Of several, one the words name whole, else the shortest
    /// name they begin: "goo" is Google, not Google Maps. The Mac's rule,
    /// without the sites it learns.
    static func match(_ typed: String) -> SearchSite? {
        let word = typed.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard word.count >= 2, !word.contains("/") else { return nil }
        let spaced = word.contains(" ")
        func names(_ site: SearchSite) -> [String] {
            if spaced { return site.name.contains(" ") ? [site.name.lowercased()] : [] }
            return [site.name.lowercased().replacingOccurrences(of: " ", with: ""), site.host] + site.aliases
        }
        var best: (site: SearchSite, length: Int, whole: Bool)?
        for site in builtIn {
            let fits = names(site).filter { $0.hasPrefix(word) }
            guard let length = fits.map(\.count).min() else { continue }
            let whole = fits.contains(word)
            if let now = best {
                if now.whole && !whole { continue }
                if now.whole == whole && now.length <= length { continue }
            }
            best = (site, length, whole)
        }
        return best?.site
    }

    /// What was typed, if it ends with the two spaces that take the site it
    /// names: "reddit  ", or "reddit. " once the keyboard has made the two
    /// spaces a full stop. The words without them, or nil.
    static func doubleSpaced(_ typed: String) -> String? {
        guard typed.hasSuffix("  ") || typed.hasSuffix(". ") else { return nil }
        let words = String(typed.dropLast(2))
        guard !words.isEmpty, !words.hasSuffix(" "), !words.hasSuffix(".") else { return nil }
        return words
    }
}
