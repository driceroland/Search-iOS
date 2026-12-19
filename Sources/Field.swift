import SwiftUI

/// The address field: the pill, lifted above the keyboard, with what it thinks
/// you mean above it. The first suggestion is the one Go takes, so it is the one
/// that looks taken; the rest of the address it guessed is typed in for you,
/// selected, as on the Mac.
///
/// On an empty tab it is the only thing on screen, with the Mac's slow breath
/// under it. Drag it down, or tap the page, to put it away.
struct Field: View {
    @ObservedObject var browser: Browser
    let space: Namespace.ID

    @FocusState private var typing: Bool
    @State private var shake: CGFloat = 0
    @State private var refused = false
    @State private var drop: CGFloat = 0
    @ObservedObject private var prefs = Prefs.shared
    /// New tab's pages, with "Swipe left for all bookmarks": 0 the usual
    /// one, 1 every bookmark. `slide` is the finger's way between them.
    @State private var page = 0
    @State private var slide: CGFloat = 0
    @State private var across: CGFloat = 390
    /// Which way the drag went first: down puts the field away, sideways
    /// turns New tab's page. Decided once per drag.
    @State private var sideways: Bool?
    /// The address it opens on is selected, as in Safari: the first letter
    /// typed replaces it, and a tap places the caret to edit it instead.
    /// Done by the text field itself (select all), never through SwiftUI's
    /// selection binding: its indices come from the field's own copy of the
    /// text, and checking them against ours stopped the app (iOS 18 in build
    /// 6, every iOS in build 8). Text put in by code leaves the caret at its
    /// end, which is what Fill In wants.
    private var blank: Bool { browser.active?.isBlank ?? true }

    /// Put text in the field with the caret after it, to go on typing.
    private func fill(_ text: String) {
        browser.typed = text
    }

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)

            if !(browser.offers.isEmpty && browser.searches.isEmpty && browser.siteOffer == nil) {
                offers
                    .transition(.scale(0.98, anchor: .bottom).combined(with: .opacity))
            } else if blank, browser.typed.isEmpty {
                // A new tab: where one usually goes, ready to be tapped.
                starts
                    .transition(.opacity)
            }

            field
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { across = $0 }
        .offset(y: drop)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if sideways == nil {
                        sideways = paged && abs(value.translation.width) > abs(value.translation.height)
                    }
                    if sideways == true {
                        var x = value.translation.width
                        // Past either end it gives a little, and no more.
                        if (page == 0 && x > 0) || (page == 1 && x < 0) { x *= 0.22 }
                        slide = x
                    } else {
                        drop = max(0, value.translation.height)
                    }
                }
                .onEnded { value in
                    defer { sideways = nil }
                    if sideways == true {
                        let landing = value.translation.width + value.velocity.width * 0.15
                        var next = page
                        if page == 0, landing < -across * 0.22 { next = 1 }
                        if page == 1, landing > across * 0.22 { next = 0 }
                        if next != page { Feel.cross() }
                        withAnimation(still ? Motion.quick : Motion.settle) {
                            page = next
                            slide = 0
                        }
                        return
                    }
                    let landing = value.translation.height + value.velocity.height * 0.15
                    if landing > 90 {
                        browser.dismiss()
                    }
                    withAnimation(Motion.settle) { drop = 0 }
                }
        )
        // Always there, hidden while the pill shows: it takes the caret when
        // it's raised and gives it back when it's put away.
        .onChange(of: browser.editing, initial: true) { _, raised in
            typing = raised
            // Each New tab opens on its usual page.
            if !raised { page = 0; slide = 0 }
            // Put away, the field forgets a refusal: the next tab's field
            // starts plain.
            if !raised, refused { refused = false }
            guard raised else { return }
            // Selected once the field has the caret: before, the focus
            // change drops it. Sent to whatever has the caret: the field.
            DispatchQueue.main.async {
                guard browser.editing, !browser.typed.isEmpty else { return }
                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
            }
        }
        .onChange(of: browser.refusals) { _, _ in
            Feel.refuse()
            shake = 0
            refused = true
            withAnimation(.easeOut(duration: 0.5)) { shake = 1 }
            // Said once, with the shake: the red goes after it, as it did
            // only on typing (an empty Go kept it on every tab after).
            let count = browser.refusals
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                guard browser.refusals == count else { return }
                withAnimation(Motion.quick) { refused = false }
            }
        }
        .onChange(of: browser.typed) { _, _ in
            withAnimation(Motion.quick) { refused = false }
        }
        .animation(Motion.settle, value: browser.offers)
        .animation(Motion.settle, value: browser.siteOffer)
        .animation(Motion.quick, value: browser.site)
        .animation(Motion.settle, value: browser.searches)
    }

    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.papered) private var papered

    /// New tab has a second page: turned on, and nothing typed.
    private var paged: Bool {
        prefs.startPages && blank && browser.typed.isEmpty
            && browser.offers.isEmpty && browser.searches.isEmpty && browser.siteOffer == nil
    }

    /// New tab's tiles; with the second page on, every bookmark one swipe
    /// to the left, and two dots to say so.
    @ViewBuilder private var starts: some View {
        if prefs.startPages {
            VStack(spacing: 12) {
                ZStack(alignment: .bottom) {
                    Start(browser: browser)
                        .offset(x: -CGFloat(page) * across + slide)
                        .opacity(page == 0 || slide != 0 ? 1 : 0)
                        .accessibilityHidden(page != 0)
                    Start(browser: browser, all: true)
                        .offset(x: CGFloat(1 - page) * across + slide)
                        .opacity(page == 1 || slide != 0 ? 1 : 0)
                        .accessibilityHidden(page != 1)
                }
                HStack(spacing: 7) {
                    ForEach(0..<2, id: \.self) { index in
                        Circle()
                            .fill(papered ? Color.white.opacity(index == page ? 1 : 0.45) : (index == page ? Palette.ink : Palette.muted.opacity(0.45)))
                            .frame(width: 6, height: 6)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture {
                    Feel.tick()
                    withAnimation(still ? Motion.quick : Motion.settle) { page = 1 - page }
                }
                .accessibilityElement()
                .accessibilityLabel(page == 0 ? "New tab" : "Bookmarks")
                .accessibilityHint("Shows the other page")
                .accessibilityAddTraits(.isButton)
            }
            // The whole of it takes the swipe, between the tiles too.
            .contentShape(Rectangle())
        } else {
            Start(browser: browser)
        }
    }

    private var offers: some View {
        VStack(spacing: 2) {
            if let named = browser.siteOffer {
                SiteOfferRow(site: named) { browser.enter(named) }
            }
            ForEach(Array((browser.offers + browser.searches).enumerated()), id: \.element.id) { index, offer in
                Button {
                    Feel.tick()
                    browser.take(offer)
                } label: {
                    HStack(spacing: 10) {
                        if offer.search {
                            Image(systemName: "magnifyingglass")
                                .font(.scaled(13))
                                .foregroundStyle(Palette.muted)
                        }
                        Text(offer.key)
                            .font(.scaled(15, weight: index == 0 && browser.siteOffer == nil ? .medium : .regular))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        if !offer.title.isEmpty {
                            Text(offer.title)
                                .font(.scaled(14))
                                .foregroundStyle(Palette.muted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if offer.tab != nil {
                            // Already open: taking it goes to that tab.
                            Label("Switch to tab", systemImage: "square.on.square")
                                .labelStyle(.titleAndIcon)
                                .font(.scaled(12.5))
                                .foregroundStyle(Palette.muted)
                                .fixedSize()
                        } else {
                            // Into the field, not gone to: to go on typing
                            // from it, as in Safari.
                            Button {
                                Feel.tick()
                                fill(offer.search ? offer.key + " " : Address.pretty(offer.url))
                            } label: {
                                Image(systemName: "arrow.up.left")
                                    .font(.scaled(14, weight: .medium))
                                    .foregroundStyle(Palette.muted)
                                    .frame(width: 40, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Fill In")
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, offer.tab != nil ? 14 : 2)
                    .frame(height: 44)
                    .background(
                        // The box's corner less its padding: the two curves
                        // run side by side, not a tighter one inside a round one.
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(index == 0 && browser.siteOffer == nil ? Palette.wash : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(Glass(shape: RoundedRectangle(cornerRadius: 24, style: .continuous)))
    }

    private var field: some View {
        HStack(spacing: 10) {
            if let named = browser.site {
                // The site the words go to; a tap takes it away.
                Button {
                    Feel.tick()
                    browser.leaveSite()
                } label: {
                    HStack(spacing: 5) {
                        SiteIcon(url: named.home, size: 16)
                        Text(named.name)
                            .font(.scaled(14, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(Capsule().fill(Palette.wash))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, -8)
                .accessibilityLabel(Text("Stop searching \(named.name)"))
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            ZStack(alignment: .leading) {
                if browser.typed.isEmpty {
                    Group {
                        if let named = browser.site {
                            Text("Search \(named.name)")
                        } else {
                            Text(browser.active?.isPrivate == true ? LocalizedStringKey("Private: search or enter an address") : LocalizedStringKey("Search or enter an address"))
                        }
                    }
                    .foregroundStyle(Palette.ink.opacity(0.3))
                    .lineLimit(1)
                }
                // What it guessed, after what you typed, in the selection's
                // grey: Go takes it, another letter replaces it.
                if let ending = browser.ending {
                    (Text(browser.typed).foregroundStyle(.clear)
                        + Text(ending).foregroundStyle(Palette.ink.opacity(0.4)))
                        .lineLimit(1)
                }
                TextField("", text: $browser.typed)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Palette.ink)
                    .focused($typing)
                    .keyboardType(.webSearch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { browser.submit() }
            }
            .font(.scaled(16))

            if !browser.typed.isEmpty || browser.site != nil {
                Button {
                    if browser.typed.isEmpty { browser.leaveSite() } else { browser.typed = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.scaled(16))
                        .foregroundStyle(Palette.faint)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Said for what it does, as the site's chip says it: the
                // symbol alone read "Close".
                .accessibilityLabel(browser.typed.isEmpty
                    ? Text("Stop searching \(browser.site?.name ?? "")")
                    : Text("Clear"))
                .transition(.opacity)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .frame(height: 52)
        .background {
            ZStack {
                if blank { Breath(radius: 18) }
                Glass(shape: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.red.opacity(refused ? 0.35 : 0), lineWidth: 1)
                    )
                    .matchedGeometryEffect(id: "pill", in: space, isSource: browser.editing)
            }
        }
        .modifier(Shake(travel: shake))
        .animation(Motion.quick, value: browser.typed.isEmpty)
    }
}

/// A new tab's few suggestions before anything is typed: the bookmarks at
/// the top of the list, then the sites visited most. Nothing if there are
/// none yet: no sponsored tiles, no news.
struct Start: View {
    @ObservedObject var browser: Browser
    /// New tab's second page: every bookmark, not only the first eight,
    /// and nothing else.
    var all = false
    @ObservedObject private var bookmarks = Bookmarks.shared
    @ObservedObject private var prefs = Prefs.shared
    @State private var icons: [String: UIImage] = [:]

    /// The top of the bookmarks, folders as well as sites, in their order.
    /// Each keeps its own place: two on one site are two tiles, not one
    /// tile and a hole.
    private var marks: [Bookmark] {
        var seen = Set<String>()
        return bookmarks.roots.filter { mark in
            if mark.isFolder { return true }
            guard let raw = mark.url, URL(string: raw) != nil else { return false }
            return seen.insert(raw).inserted
        }
        .prefix(all ? 24 : 8)
        .map { $0 }
    }

    private var favourites: [Suggestion] {
        marks.compactMap { mark in
            guard let raw = mark.url, let url = URL(string: raw) else { return nil }
            return Suggestion(key: raw, title: mark.title, url: url)
        }
    }

    private var often: [Suggestion] {
        let known = Set(favourites.map { Address.host($0.url) })
        return browser.history.top(12)
            .filter { !known.contains(Address.host($0.url)) }
            .prefix(8)
            .map { Suggestion(key: $0.key, title: "", url: $0.url) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if all {
                if marks.isEmpty {
                    Text("Bookmarks you add show up here.")
                        .font(.scaled(14))
                        .modifier(OverPaper(muted: true))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                } else {
                    bookmarksGroup
                }
            } else {
                if prefs.startBookmarks, !marks.isEmpty { bookmarksGroup }
                if prefs.startOften, !often.isEmpty { group("Often visited", often, removable: true) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 8)
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: Favicons.came)) { _ in load() }
    }

    private var bookmarksGroup: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bookmarks")
                    .font(.scaled(13, weight: .medium))
                    .modifier(OverPaper(muted: true))
                Spacer()
                if all {
                    Button {
                        Feel.tick()
                        browser.bookmarkFolder = nil
                        browser.showingBookmarks = true
                    } label: {
                        Text("Edit")
                            .font(.scaled(13, weight: .medium))
                            .modifier(OverPaper())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                ForEach(marks) { mark in
                    if let raw = mark.url, let url = URL(string: raw) {
                        tile(Suggestion(key: raw, title: mark.title, url: url), bookmark: mark.id)
                    } else {
                        Button {
                            Feel.tick()
                            browser.bookmarkFolder = mark.id
                            browser.showingBookmarks = true
                        } label: {
                            label(title: mark.title) {
                                Image(systemName: "folder")
                                    .font(.scaled(20))
                                    .foregroundStyle(Palette.ink)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func label<Icon: View>(title: String, still: Bool = false, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 6) {
            icon()
                .frame(width: 58, height: 58)
                .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: !still, else: Palette.wash)
            Text(title)
                .font(.scaled(11.5))
                .modifier(OverPaper())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    /// A site on New tab. Held: kept or let go (a bookmark taken away, a
    /// frequent site bookmarked or dropped). The tile stays where it is
    /// under the finger: its glass doesn't answer the press, the menu does.
    private func tile(_ site: Suggestion, bookmark: Bookmark.ID? = nil, removable: Bool = false) -> some View {
        Button {
            Feel.tick()
            browser.take(site)
        } label: {
            label(title: site.title.isEmpty ? Address.host(site.url) : site.title, still: true) {
                Mark(icon: icons[Favicons.key(site.url) ?? ""], letter: String(Address.host(site.url).prefix(1)).uppercased(), size: 30)
            }
        }
        .buttonStyle(.plain)
        // The keyboard this menu takes away keeps its place (Keyboard.fieldUp):
        // the tiles stay under the finger.
        .contextMenu {
            if let bookmark {
                Button(role: .destructive) {
                    withAnimation(Motion.quick) { bookmarks.remove(bookmark) }
                } label: {
                    Label("Remove from Bookmarks", systemImage: "minus.circle")
                }
            }
            if removable {
                if !bookmarks.contains(site.url) {
                    Button {
                        Feel.tick()
                        withAnimation(Motion.quick) { bookmarks.add(site.url, title: "") }
                        browser.say(String(localized: "Added to Bookmarks"))
                    } label: {
                        Label("Add to Bookmarks", systemImage: "book")
                    }
                }
                Button(role: .destructive) {
                    withAnimation(Motion.quick) {
                        browser.history.remove(site: site.key)
                        browser.objectWillChange.send()
                    }
                } label: {
                    Label("Remove from Often Visited", systemImage: "minus.circle")
                }
            }
        }
    }

    private func group(_ title: LocalizedStringKey, _ sites: [Suggestion], removable: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.scaled(13, weight: .medium))
                .modifier(OverPaper(muted: true))
                .padding(.leading, 8)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 12) {
                ForEach(sites) { site in tile(site, removable: removable) }
            }
        }
    }

    private func load() {
        for site in favourites + often {
            guard let key = Favicons.key(site.url) else { continue }
            if let icon = Favicons.shared.cached(site.url) {
                icons[key] = icon
            } else {
                Favicons.shared.prefetch(site.url)
            }
        }
    }
}

/// The first suggestion when the words name a site: its search, a tap or two
/// spaces away (SiteSearch.swift).
private struct SiteOfferRow: View {
    let site: SearchSite
    let take: () -> Void

    var body: some View {
        Button {
            take()
        } label: {
            HStack(spacing: 10) {
                SiteIcon(url: site.home, size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Search \(site.name)")
                        .font(.scaled(15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text("Tap space twice to search this site")
                        .font(.scaled(12.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        Image(systemName: "space")
                            .font(.scaled(11, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 26, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.wash))
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.wash))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
