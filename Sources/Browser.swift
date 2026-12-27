import SwiftUI
import WebKit
import Combine

// Everything the app knows: which tabs exist, which one is showing, and what is
// summoned over it.

@MainActor
final class Browser: NSObject, ObservableObject {
    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var activeID: Tab.ID?

    @Published var editing = false {
        didSet {
            Keyboard.fieldUp = editing
            // The keyboard leaves the moment the field is put away, not when
            // the field's own exit has finished animating: until then the
            // field would still be first responder, and the keyboard would
            // wait for it.
            if oldValue, !editing {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                NotificationCenter.default.post(name: Keyboard.release, object: nil)
            }
        }
    }
    @Published var typed = "" {
        didSet {
            // Two spaces after a site's name: into that site's search.
            // Taken once the keyboard's own change is through: emptied from
            // inside it, the text field kept its own "red " beside the chip.
            if site == nil, let words = SiteSearch.doubleSpaced(typed), let named = SiteSearch.match(words) {
                let now = typed
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.site == nil, self.typed == now else { return }
                    self.enter(named)
                }
                return
            }
            guess()
        }
    }
    /// The site whose search what is typed goes to (its chip in the field),
    /// or nil for the engine. See SiteSearch.swift.
    @Published private(set) var site: SearchSite?
    /// The site the words typed so far name: offered first as "Search …".
    @Published private(set) var siteOffer: SearchSite?
    @Published private(set) var offers: [Suggestion] = []
    @Published private(set) var ending: String?
    /// Asked for the sheet of every tab. The sheet's own position belongs to
    /// the gesture that moves it; this only says where it should end up.
    @Published var showingTabs = false
    /// Which tabs the tabs screen shows: the private ones, or the others.
    /// Follows the page in front while the screen is away.
    @Published var privateView = false
    /// The pill held: the page's own menu.
    @Published var holding = false
    /// The system's find bar is up; the pill steps aside for it.
    @Published var finding = false
    @Published var settings = false
    /// The bookmarks, and the other devices' tabs.
    @Published var showingBookmarks = false
    /// The folder the bookmarks open on (a folder tapped on New tab).
    var bookmarkFolder: Bookmark.ID?
    @Published var showingOthers = false
    /// "This site", out of the page's menu.
    @Published var siteSheet = false
    /// Hide Elements: the page in front is being picked from (Site.swift).
    @Published var zapping: Zapping?
    /// The screen has room for the sidebar (Shell), whether or not it shows.
    @Published var roomy = false
    /// What a private tab took off its pages: for that tab only, never
    /// written down.
    var passingVeils: [UUID: [Veil]] = [:]
    /// The hidden thing shown again, outlined, from This site's list.
    @Published var peekedVeil: String?
    /// Held the count: close every tab?
    @Published var askingCloseAll = false
    /// The flame tapped: asked once before everything goes.
    @Published var askingFire = false
    /// Private tabs behind Face ID until it's given.
    @Published var locked = false
    /// The last tab closed from the tabs and the fresh one that took its
    /// place: the fresh page grows from the closed card's spot at once,
    /// instead of waiting for a card of its own to be laid out first.
    var tookPlace: (old: Tab.ID, new: Tab.ID)?
    /// What the search engine proposes for the words typed, when asked to.
    @Published private(set) var searches: [Suggestion] = []
    private var asking: URLSessionDataTask?
    /// Pages closed lately, newest first, to bring back.
    @Published private(set) var closed: [Session.Entry] = []
    private var findWatch: NSObjectProtocol?
    /// The last page that asked something (alert, confirm, prompt), when
    /// it was answered, and how many it asked in a row, each the moment the
    /// one before was answered.
    private var questions: (page: ObjectIdentifier, at: Date, inARow: Int)?
    /// What the page in front is asking now, put away when the private
    /// tabs lock (lock()).
    weak var question: UIViewController?
    /// Bumped when what was typed can't be anywhere. The field shivers.
    @Published private(set) var refusals = 0
    /// A word over the pill, and gone: the Mac's toasts.
    @Published private(set) var toast: String?
    /// What a tap on the toast does, when it offers something ("Open").
    @Published private(set) var toastAction: (() -> Void)?
    private var toastTimer: DispatchWorkItem?

    let history = History()
    /// How far the pill is folded. Its own object, so that a page scrolling
    /// redraws the pill and nothing else.
    let chrome = Chrome()
    /// The screen's safe area, for telling each page how much of it the
    /// status bar and the pill cover.
    var safe = EdgeInsets() { didSet { if safe != oldValue { cover(); rail = Rail.of(safe) } } }
    /// The column beside the camera, where the Duo's screens have one.
    @Published private(set) var rail = Rail()
    /// Whether this iPhone has a hinge (iPhone Duo), learned at launch so
    /// pages run the full width under the camera column without affecting
    /// other iPhones.
    private(set) var foldable = false

    func markFoldable() {
        guard !foldable else { return }
        foldable = true
        cover()
    }

    private var bag = Set<AnyCancellable>()
    private var saving = false

    var active: Tab? { tabs.first { $0.id == activeID } }
    var activeIndex: Int? { tabs.firstIndex { $0.id == activeID } }
    var completed: String { typed + (ending ?? "") }
    var pinnedCount: Int { tabs.filter { $0.pin != nil }.count }

    /// The page either side of this one, as walking the pill reaches them.
    func neighbour(_ step: Int) -> Tab? {
        guard let here = activeIndex else { return nil }
        let there = here + step
        return tabs.indices.contains(there) ? tabs[there] : nil
    }

    override init() {
        super.init()
        defer {
            offering = Offering(self, prefs: .shared)
            Sync.shared.browser = self
            if Prefs.shared.sync { Sync.shared.start() }
        }
        Shield.shared.compile()
        chrome.moved = { [weak self] in
            guard let self, let tab = self.active else { return }
            self.cover(tab)
        }
        Favicons.shared.arrived = { [weak self] key, image in
            for tab in self?.tabs ?? [] where tab.address.flatMap(Favicons.key) == key {
                tab.icon = image
            }
        }
        // Dark pages turned on or off, switched for a site, or Search
        // turned light or dark (Dusk.swift): every open page follows.
        Dusk.shared.$revision
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.redusk() } }
            .store(in: &bag)
        // Whichever tab comes to the front loads, if it hasn't yet: one
        // brought back from yesterday, or a pin from another device.
        $activeID
            .removeDuplicates()
            .sink { [weak self] id in self?.tabs.first { $0.id == id }?.wake() }
            .store(in: &bag)
        let saved = Session.read()
        guard !saved.tabs.isEmpty else {
            adopt(Tab())
            // Not under the welcome: the keyboard came up over it with no
            // field in sight. The welcome opens the field when it's done.
            editing = Prefs.shared.welcomed
            return
        }
        // Every tab comes back with its address, title and picture, and
        // none loads until it's shown: the one in front now, the rest when
        // they're reached. Nine tabs from yesterday cost nothing today.
        // Tabs left alone longer than asked are closed on the way in;
        // pinned ones never.
        let limit = Prefs.shared.autoClose.interval
        for entry in saved.tabs {
            guard let url = URL(string: entry.url) else { continue }
            if let limit, entry.pin == nil, let seen = entry.seen, Date().timeIntervalSince(seen) > limit {
                Snapshots.remove(entry.key ?? "")
                continue
            }
            let tab = Tab(key: entry.key ?? UUID().uuidString)
            prepare(tab)
            tab.pin = entry.pin
            tab.pinID = entry.pinID
            tab.pinHome = entry.home.flatMap(URL.init(string:))
            tab.pinName = entry.pinName
            tab.seen = entry.seen ?? Date()
            tab.restore(url, title: entry.title, history: entry.history)
            if tab.icon == nil { Favicons.shared.prefetch(url) }
            tabs.append(tab)
        }
        closed = Session.readClosed()
        if tabs.isEmpty || saved.active < 0 {
            // Left on a new tab (or a private one): back on a new tab.
            let fresh = Tab()
            prepare(fresh)
            tabs.append(fresh)
            activeID = fresh.id
            editing = Prefs.shared.welcomed
        } else {
            activeID = tabs[min(max(0, saved.active), tabs.count - 1)].id
        }
        active?.wake()
        Snapshots.prune(keeping: Set(tabs.map(\.key)))
    }

    /// The page offered to one's own Mac, while Handoff is on.
    private(set) var offering: Offering?

    /// The app going to the background: the page in front is pictured, so it
    /// is what comes back first next time.
    func rest() {
        active?.capture()
        remember(now: true)
    }

    // MARK: - tabs

    func newTab(private: Bool = false) {
        // Already on an empty new tab: that one, not another beside it.
        if let here = active, here.isBlank, here.pin == nil, here.isPrivate == `private` {
            chrome.unfold(animated: false)
            site = nil
            typed = ""
            editing = true
            showingTabs = false
            return
        }
        // From the tabs, the page in front is hidden under its picture:
        // pictured again it would come out blank.
        if !showingTabs { active?.capture() }
        let tab = `private`
            ? Tab(configuration: Web.configuration(private: true), isPrivate: true)
            : Tab()
        adopt(tab)
        activeID = tab.id
        chrome.unfold(animated: false)
        site = nil
        typed = ""
        editing = true
        showingTabs = false
    }

    /// A link from another app.
    func open(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return }
        // An empty private tab in front (the app icon's New Private Tab)
        // doesn't take a link from another app: that one is ordinary.
        if let active, active.isBlank, !active.isPrivate {
            active.go(to: url)
        } else {
            active?.capture()
            let tab = Tab()
            adopt(tab)
            activeID = tab.id
            tab.go(to: url)
        }
        editing = false
        showingTabs = false
        holding = false
        chrome.unfold(animated: false)
        remember()
    }

    /// Drops an untouched new tab when leaving it for another tab.
    private func dropBlank(leaving next: Tab) {
        guard let here = active, here.isBlank, here.pin == nil, here.id != next.id else { return }
        tabs.removeAll { $0.id == here.id }
        here.close()
        if here.isPrivate, !tabs.contains(where: \.isPrivate) {
            Web.forgetPrivate()
            locked = false
        }
    }

    func select(_ tab: Tab) {
        // Picked from the tabs: the page was pictured as it went into its
        // card, and is hidden under that picture now, so pictured again it
        // would come out blank.
        let fromTabs = showingTabs
        showingTabs = false
        guard tab.id != activeID else { return }
        if !fromTabs { active?.capture() }
        dropBlank(leaving: tab)
        tab.seen = Date()
        activeID = tab.id
        editing = false
        chrome.unfold(animated: false)
        remember()
    }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        // A pinned tab is put down, not closed: the letter keeps its place.
        if tab.pin != nil {
            tab.close()
            let fresh = Tab()
            prepare(fresh)
            fresh.pin = tab.pin
            fresh.pinID = tab.pinID
            fresh.pinHome = tab.pinHome
            fresh.pinName = tab.pinName
            // Back to the page it was pinned at, as a pin in Arc goes home.
            if let url = tab.pinHome ?? tab.address { fresh.go(to: url) }
            tabs[index] = fresh
            if activeID == tab.id { activeID = fresh.id }
            remember()
            return
        }
        bury(tab)
        tab.close()
        tabs.remove(at: index)
        // The last private tab gone: its cookie jar goes with it.
        if tab.isPrivate, !tabs.contains(where: \.isPrivate) { Web.forgetPrivate() }
        if tabs.isEmpty {
            activeID = nil
            newTab()
            if let fresh = activeID { tookPlace = (tab.id, fresh) }
            return
        }
        if activeID == tab.id { activeID = tabs[min(index, tabs.count - 1)].id }
        if !tabs.contains(where: \.isPrivate) { locked = false }
        remember()
    }

    /// A closed page, kept to be brought back. Never a private one.
    private func bury(_ tab: Tab) {
        guard !tab.isPrivate, let url = tab.address, url.scheme?.hasPrefix("http") == true else { return }
        closed.insert(Session.Entry(url: url.absoluteString, title: tab.title, pin: nil, key: nil), at: 0)
        if closed.count > 20 { closed.removeLast(closed.count - 20) }
        Session.writeClosed(closed)
    }

    /// The last page closed, or the one picked, open again in front.
    func reopen(_ entry: Session.Entry? = nil) {
        guard let entry = entry ?? closed.first, let url = URL(string: entry.url) else {
            say(String(localized: "Nothing to reopen"))
            return
        }
        closed.removeAll { $0.url == entry.url && $0.title == entry.title }
        Session.writeClosed(closed)
        // An empty tab in front takes it; otherwise it comes back beside it.
        if let here = active, here.isBlank, !here.isPrivate {
            here.go(to: url)
        } else {
            active?.capture()
            let tab = Tab()
            prepare(tab)
            let here = activeIndex.map { $0 + 1 } ?? tabs.count
            tabs.insert(tab, at: min(here, tabs.count))
            tab.go(to: url)
            activeID = tab.id
        }
        editing = false
        showingTabs = false
        chrome.unfold(animated: false)
        remember()
    }

    /// The list of closed pages, gone with the history.
    func forgetClosed() {
        closed = []
        Session.writeClosed([])
    }

    /// Every tab but the pinned ones.
    func closeAll() {
        let going = tabs.filter { $0.pin == nil }
        for tab in going.reversed() { bury(tab) }
        for tab in going { tab.close() }
        tabs.removeAll { $0.pin == nil }
        Web.forgetPrivate()
        locked = false
        activeID = nil
        newTab()
        remember()
    }

    /// The Fire button: every tab but the pins, private ones too, the
    /// history, the closed pages, the icons and every site's cookies and
    /// data. Nothing is kept to bring back. Pins stay, back at their page.
    func burn() {
        let going = tabs.filter { $0.pin == nil }
        for tab in going { tab.close() }
        tabs.removeAll { $0.pin == nil }
        Web.forgetPrivate()
        locked = false
        history.forget()
        Favicons.shared.forgetAll()
        forgetClosed()
        activeID = nil
        newTab()
        remember()
        // The pins go home, as when one is closed, once the sites' data is
        // gone: loaded before, they would set their cookies again.
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        ) { [weak self] in
            guard let self else { return }
            for tab in self.tabs where tab.pin != nil { self.close(tab) }
            if let blank = self.tabs.first(where: { $0.pin == nil && $0.isBlank }) { self.activeID = blank.id }
        }
    }

    /// A tab dragged to another place among the others.
    /// The tab in front, picked from the tabs by a drag that's still under
    /// way: the tabs stay, for now.
    func hold(_ tab: Tab) {
        guard tab.id != activeID else { return }
        dropBlank(leaving: tab)
        tab.seen = Date()
        activeID = tab.id
        editing = false
        chrome.unfold(animated: false)
        remember()
    }

    func move(_ tab: Tab, before target: Tab) {
        guard tab.id != target.id,
              let from = tabs.firstIndex(where: { $0.id == tab.id }),
              let to = tabs.firstIndex(where: { $0.id == target.id }),
              (tab.pin == nil) == (target.pin == nil)
        else { return }
        tabs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        remember()
    }

    func pin(_ tab: Tab) {
        // The sheet lists pins from the tabs; a pin set or taken off is a
        // change to the list even when no tab moves.
        objectWillChange.send()
        guard tab.pin == nil else {
            tab.pin = nil
            tab.pinID = nil
            tab.pinHome = nil
            tab.pinName = nil
            // The last one, by hand: the only empty list iCloud may get.
            if !tabs.contains(where: { $0.pin != nil }) { Sync.shared.pinsClearedByHand = true }
            remember()
            return
        }
        Sync.shared.pinsClearedByHand = false
        let host = tab.address.map { Address.host($0) } ?? ""
        tab.pinID = UUID()
        tab.pinHome = tab.address
        tab.pin = host.first.map { String($0).uppercased() } ?? "•"
        if let here = tabs.firstIndex(where: { $0.id == tab.id }) {
            let home = max(0, pinnedCount - 1)
            if here != home {
                tabs.move(fromOffsets: IndexSet(integer: here), toOffset: home > here ? home + 1 : home)
            }
        }
        remember()
    }

    /// A tab made elsewhere (a pin from iCloud), ready to be put in.
    func bring(_ tab: Tab) { prepare(tab) }

    /// The tabs in a new order, from iCloud's pins.
    func setTabs(_ next: [Tab]) {
        for tab in tabs where !next.contains(tab) { tab.close() }
        tabs = next
        if !tabs.contains(where: { $0.id == activeID }) { activeID = tabs.first?.id }
    }

    private func adopt(_ tab: Tab) {
        prepare(tab)
        tabs.append(tab)
        if activeID == nil { activeID = tab.id }
    }

    /// Tells every page what the status bar and the pill cover, so a page's
    /// fixed bar or button at the bottom sits above the pill, as it does
    /// above Safari's, while the page itself still runs under it.
    func cover() {
        for tab in tabs { cover(tab) }
    }

    private func cover(_ tab: Tab) {
        guard safe.bottom > 0 || safe.top > 0 || foldable else { return }
        let foot = Metrics.foot(safe.bottom)
        let least = Metrics.footFolded(safe.bottom)
        // As in Safari: what the bar covers follows the bar as it folds, so
        // a page's fixed button at the bottom goes down with it.
        let now = foot - (foot - least) * chrome.fold
        tab.cover(top: safe.top, bottom: now, least: least, most: foot, wide: foldable)
    }

    private func prepare(_ tab: Tab) {
        tab.web.navigationDelegate = self
        tab.web.uiDelegate = self
        if !tab.web.gestureRecognizers.orEmpty.contains(where: { $0 is Peeker }) {
            tab.web.addGestureRecognizer(Peeker { [weak self, weak tab] url in
                guard let self, let tab, self.peek == nil, self.zapping == nil, self.tabs.contains(tab) else { return }
                self.peek(url, from: tab)
            })
        }
        if !tab.web.gestureRecognizers.orEmpty.contains(where: { $0 is Swiper }) {
            tab.web.addGestureRecognizer(Swiper(web: tab.web))
        }
        let controller = tab.web.configuration.userContentController
        controller.removeScriptMessageHandler(forName: Zap.handler)
        controller.add(ZapRelay(self), name: Zap.handler)
        cover(tab)
        tab.scrolled = { [weak self, weak tab] event in
            guard let self, let tab, tab.id == self.activeID else { return }
            self.chrome.follow(event)
        }
        tab.$address
            .removeDuplicates { $0.flatMap(Favicons.key) == $1.flatMap(Favicons.key) }
            .sink { [weak tab] url in
                // Another site: its own icon if one is known, its letter if not.
                tab?.icon = url.flatMap { Favicons.shared.cached($0) }
            }
            .store(in: &bag)
        tab.$address
            .dropFirst()
            .sink { [weak self] _ in self?.remember() }
            .store(in: &bag)
    }

    // MARK: - the page's own menu

    /// The article alone, or the page again.
    func read(_ tab: Tab) {
        if tab.reading {
            tab.reading = false
            tab.web.reload()
            return
        }
        tab.web.evaluateJavaScript(Reader.script) { [weak self, weak tab] answer, _ in
            MainActor.assumeIsolated {
                if (answer as? String) == "read" {
                    tab?.reading = true
                } else {
                    Feel.refuse()
                    self?.say(String(localized: "Nothing to read here"))
                }
            }
        }
    }

    /// Ads on or off for the site this tab is on, for this page and every
    /// one after it on the site.
    func shield(_ tab: Tab) {
        guard let host = tab.address?.host()?.lowercased() else { return }
        let off = !Shield.shared.isPaused(on: host)
        Shield.shared.pause(host, off)
        say(off ? String(localized: "Ads allowed on \(Address.host(tab.address!))") : String(localized: "Ads blocked on \(Address.host(tab.address!))"))
        tab.web.reload()
    }

    /// The share sheet, with the page itself among the things shared, so
    /// iOS can offer to add it to the Home Screen.
    func share(_ tab: Tab) {
        guard let url = tab.address else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = tab.label
        info.outputType = .general
        Present.share([url, tab.web, info, tab.web.viewPrintFormatter()], extra: [PDFActivity(tab: tab)])
    }

    /// The system's own find bar, over the keyboard.
    func find(_ tab: Tab) {
        finding = true
        tab.web.findInteraction?.presentFindNavigator(showingReplace: false)
        // The find bar rides on the keyboard and goes with it.
        findWatch = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                withAnimation(Motion.quick) { self.finding = false }
                if let watch = self.findWatch { NotificationCenter.default.removeObserver(watch) }
                self.findWatch = nil
            }
        }
    }

    func say(_ words: String, action: (() -> Void)? = nil) {
        toastTimer?.cancel()
        withAnimation(Motion.settle) {
            toast = words
            toastAction = action
        }
        let gone = DispatchWorkItem { [weak self] in
            withAnimation(Motion.settle) {
                self?.toast = nil
                self?.toastAction = nil
            }
        }
        toastTimer = gone
        // Longer when it offers something, so there is time to take it.
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 1.7 : 5), execute: gone)
    }

    /// The toast tapped: what it offered, then it goes.
    func takeToast() {
        guard let action = toastAction else { return }
        toastTimer?.cancel()
        withAnimation(Motion.settle) {
            toast = nil
            toastAction = nil
        }
        action()
    }

    /// A link held and sent to a tab of its own, in front or behind.
    // MARK: - a link held

    /// A link held: its page, live, over the one it's on.
    struct Peek: Identifiable {
        let id = UUID()
        let tab: Tab
        let url: URL
    }
    @Published var peek: Peek?

    func peek(_ url: URL, from opener: Tab?) {
        let tab = opener?.isPrivate == true
            ? Tab(configuration: Web.configuration(private: true), isPrivate: true)
            : Tab()
        prepare(tab)
        // In its card nothing covers it: no clock over its top, no bar
        // over its foot. Put right when it becomes a tab.
        tab.cover(top: 0, bottom: 0, least: 0, most: 0)
        tab.go(to: url)
        unselect(opener)
        Feel.nudge()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { peek = Peek(tab: tab, url: url) }
    }

    /// The peeked page kept, as it is, scrolled where it was left: a tab
    /// beside this one, in front or behind.
    func keepPeek(behind: Bool) {
        guard let kept = peek?.tab else { return }
        unselect(active)
        PeekTap.remove(from: kept.web)
        let here = activeIndex.map { $0 + 1 } ?? tabs.count
        tabs.insert(kept, at: min(here, tabs.count))
        cover(kept)
        if behind {
            Feel.tick()
            say(String(localized: "Opened behind"))
        } else {
            active?.capture()
            activeID = kept.id
            chrome.unfold(animated: false)
        }
        // At once: the page is already where it will stay, full screen.
        peek = nil
        remember()
    }

    /// The hold that peeked a link also picked a word under it: let it go.
    /// Again when the peek closes, as iOS may pick it after the peek opens.
    private func unselect(_ tab: Tab?) {
        tab?.web.evaluateJavaScript("window.getSelection && window.getSelection().removeAllRanges()")
    }

    func dropPeek() {
        unselect(active)
        let gone = peek?.tab
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { peek = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { gone?.close() }
    }

    func open(_ url: URL, private: Bool, behind: Bool) {
        let tab = `private`
            ? Tab(configuration: Web.configuration(private: true), isPrivate: true)
            : Tab()
        prepare(tab)
        let here = activeIndex.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: min(here, tabs.count))
        tab.go(to: url)
        if behind {
            Feel.tick()
            say(String(localized: "Opened behind"))
        } else {
            active?.capture()
            activeID = tab.id
            chrome.unfold(animated: false)
        }
        remember()
    }

    // MARK: - the field

    /// The address in front, to paste somewhere else.
    func copyAddress(_ tab: Tab) {
        guard let url = tab.address else { return }
        UIPasteboard.general.url = url
        say(String(localized: "Address copied"))
    }

    /// What was copied: gone to, or searched for.
    func pasteAndGo() {
        let words = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string ?? ""
        guard let url = Address.destination(for: words) else {
            say(String(localized: "Nothing to paste"))
            return
        }
        holding = false
        if active == nil { newTab() }
        typingTab()?.go(to: url)
        putAway()
    }

    func edit() {
        // On a page of search results, the words searched for, to correct
        // them; anywhere else, the address.
        site = nil
        typed = active?.address.map {
            Engine.words(in: $0, custom: Prefs.shared.customEngine) ?? Address.pretty($0)
        } ?? ""
        holding = false
        editing = true
    }

    func dismiss() {
        putAway()
    }

    /// The field goes back to being the pill, on the keyboard's own curve,
    /// whichever way it was put away: tapped outside, dragged down, Go, or a
    /// suggestion. Said here rather than left to whoever watches `editing`,
    /// so no way out of the field can skip the animation.
    private func putAway() {
        // The keyboard is let go first, on its own: giving up the caret
        // inside the animated change made SwiftUI settle the field's exit
        // there and then, unanimated (the field vanished in one frame).
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(UIAccessibility.isReduceMotionEnabled ? Motion.quick : Keyboard.curve(0.3)) {
            editing = false
        }
        // What was typed stays while the field fades: emptied now, the
        // placeholder would flash in it on the way out. `edit` and `newTab`
        // set it afresh.
    }

    /// Into a site's search: its chip in the field, the field emptied for
    /// the words.
    func enter(_ named: SearchSite) {
        Feel.tick()
        siteOffer = nil
        site = named
        typed = ""
        // And out of the text field itself, through the field: set from
        // here, the binding's "" left UIKit's own copy ("red ") showing.
        DispatchQueue.main.async { Keyboard.emptyField() }
        offers = []
        searches = []
        ending = nil
    }

    /// Back to the engine: the chip taken away.
    func leaveSite() {
        site = nil
        guess()
    }

    func submit() {
        if let site {
            let words = typed.trimmingCharacters(in: .whitespaces)
            guard let url = words.isEmpty ? site.home : site.url(for: words) else {
                refusals += 1
                return
            }
            if active == nil { newTab() }
            typingTab()?.go(to: url)
            putAway()
            return
        }
        let target = ending != nil
            ? Address.destination(for: completed)
            : Address.destination(for: typed)
        guard let url = target else {
            refusals += 1
            return
        }
        if active == nil { newTab() }
        typingTab()?.go(to: url)
        putAway()
    }

    /// Where what was typed goes: the tab in front, but never a pin. A pin
    /// keeps its own site; a search or an address typed from it opens in a
    /// tab of its own, so the pin isn't left on the results (a tester found
    /// their searches "inside" a pin, with no way back).
    private func typingTab() -> Tab? {
        guard let here = active, here.pin != nil else { return active }
        here.capture()
        let tab = Tab()
        adopt(tab)
        activeID = tab.id
        return tab
    }

    /// A tab picked from the sidebar while a new tab waited for typing: that
    /// blank tab goes, as when an open tab is picked from the suggestions.
    func pickBeside(_ tab: Tab) {
        if let here = active, here.isBlank, here.pin == nil, here.id != tab.id {
            if editing { putAway() }
            tabs.removeAll { $0.id == here.id }
            here.close()
        }
        select(tab)
    }

    func take(_ offer: Suggestion) {
        if let id = offer.tab, let there = tabs.first(where: { $0.id == id }) {
            putAway()
            // A blank tab that was only ever for typing goes.
            if let here = active, here.isBlank, here.id != there.id {
                tabs.removeAll { $0.id == here.id }
                here.close()
            }
            select(there)
            return
        }
        typingTab()?.go(to: offer.url)
        putAway()
    }

    private func guess() {
        let words = typed.trimmingCharacters(in: .whitespaces)
        // In a site's search the words are that site's: nothing else offered.
        guard !words.isEmpty, site == nil else {
            offers = []
            searches = []
            ending = nil
            siteOffer = nil
            asking?.cancel()
            return
        }
        siteOffer = SiteSearch.match(words)
        let open = openTabs(for: words)
        var taken = Set(open.map(\.key))
        let marked = bookmarked(words).filter { !taken.contains($0.key) }
        taken.formUnion(marked.map(\.key))
        let places = history.suggestions(for: typed, limit: 4).filter { !taken.contains($0.key) }
        offers = Array((open + marked + places).prefix(4))
        ending = history.completion(for: typed, among: places)
        suggestSearches(for: words)
    }

    /// Bookmarks whose name or address has the words in it.
    private func bookmarked(_ words: String) -> [Suggestion] {
        let needle = words.lowercased()
        guard needle.count >= 2 else { return [] }
        return Bookmarks.flat(Bookmarks.shared.roots).compactMap { mark -> Suggestion? in
            guard let raw = mark.url, let url = URL(string: raw) else { return nil }
            let key = Address.pretty(url).lowercased()
            let bare = key.hasPrefix("www.") ? String(key.dropFirst(4)) : key
            guard bare.hasPrefix(needle) || bare.contains("." + needle) || mark.title.lowercased().contains(needle)
            else { return nil }
            return Suggestion(key: bare, title: mark.title, url: url)
        }
        .prefix(2)
        .map { $0 }
    }

    /// Tabs already open on what is being typed, other than this one.
    private func openTabs(for words: String) -> [Suggestion] {
        let needle = words.lowercased()
        guard needle.count >= 2 else { return [] }
        let privately = active?.isPrivate ?? false
        return tabs.compactMap { tab -> Suggestion? in
            guard tab.id != activeID, tab.isPrivate == privately, let url = tab.address else { return nil }
            let key = Address.pretty(url).lowercased()
            let bare = key.hasPrefix("www.") ? String(key.dropFirst(4)) : key
            guard bare.hasPrefix(needle) || bare.contains("." + needle) || tab.title.lowercased().contains(needle)
            else { return nil }
            return Suggestion(key: bare, title: tab.title, url: url, tab: tab.id)
        }
        .prefix(2)
        .map { $0 }
    }

    /// The engine's own suggestions, when they were asked for, and never
    /// from a private tab: what is typed goes to the engine as it is typed.
    private func suggestSearches(for words: String) {
        asking?.cancel()
        guard Prefs.shared.engineSuggestions, active?.isPrivate == false,
              Address.url(from: words) == nil,
              let url = Prefs.shared.engine.suggestions(for: words, custom: Prefs.shared.customSuggest)
        else {
            searches = []
            return
        }
        let template = Prefs.shared.searchTemplate
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let found = data.map(Engine.parseSuggestions) ?? []
            DispatchQueue.main.async {
                guard let self, self.typed.trimmingCharacters(in: .whitespaces) == words else { return }
                self.searches = found.prefix(4).compactMap { phrase in
                    Engine.url(for: phrase, template: template).map {
                        Suggestion(key: phrase, title: "", url: $0, search: true)
                    }
                }
            }
        }
        asking = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard self?.asking === task else { return }
            task.resume()
        }
    }

    // MARK: - between launches

    func remember(now: Bool = false) {
        if now {
            Session.write(shape)
            Sync.shared.publish(self)
            return
        }
        guard !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            saving = false
            Session.write(shape)
            Sync.shared.publish(self)
        }
    }

    /// What is written down: every tab that has a web address, private
    /// ones never.
    private var shape: Session.Shape {
        let kept = tabs.filter { !$0.isPrivate && $0.address?.scheme?.hasPrefix("http") == true }
        return Session.Shape(
            tabs: kept.map { tab in
                Session.Entry(
                    url: tab.address!.absoluteString, title: tab.title, pin: tab.pin, key: tab.key,
                    seen: tab.id == activeID ? Date() : tab.seen,
                    pinID: tab.pinID, home: tab.pinHome?.absoluteString, pinName: tab.pinName,
                    history: tab.history
                )
            },
            // On an empty tab or a private one, which aren't written down:
            // -1, so the next launch opens on a new tab, not the first pin.
            active: kept.firstIndex { $0.id == activeID } ?? -1
        )
    }
}

extension Browser: WKNavigationDelegate, WKUIDelegate {
    /// The page's process ended (iOS took its memory back while Search sat
    /// in the background): the page comes back where it was, history and all.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let tab = tabs.first(where: { $0.web === webView }), tab.id == activeID {
            webView.reload()
        } else if let tab = tabs.first(where: { $0.web === webView }) {
            tab.needsReload = true
        }
    }

    /// Before each page: the ad blocker goes on or off for the site it's
    /// heading to, so "off for this site" holds for the whole page. Links
    /// that aren't for a browser (mail, phone, the App Store) go to the app
    /// that handles them.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow, preferences)
            return
        }
        // In a peek a tap is for opening the page, never for following a
        // link inside it.
        if let peek, peek.tab.web === webView, action.navigationType == .linkActivated {
            decisionHandler(.cancel, preferences)
            return
        }
        if !["http", "https", "about", "data", "blob", "file"].contains(scheme) {
            decisionHandler(.cancel, preferences)
            if action.navigationType == .linkActivated || action.targetFrame?.isMainFrame != false {
                UIApplication.shared.open(url)
            }
            return
        }
        if action.targetFrame?.isMainFrame == true {
            armHiding(webView, for: url)
            // The computer's version of the site, when it was asked for.
            preferences.preferredContentMode = Sites.shared.prefs(url).desktop == true ? .desktop : .mobile
        }
        decisionHandler(.allow, preferences)
    }

    /// The site's text size and hidden bits, as soon as the page is its own.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let tab = tabs.first(where: { $0.web === webView }) else { return }
        apply(Sites.shared.prefs(tab.address), to: tab)
        tab.readGround()
        tab.readEdge(force: false)
        // A new page: what it measured is its own. Looked at once it has
        // drawn something (Dusk.swift).
        tab.duskNative = nil
        tab.duskFrames = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak tab] in
            if let self, let tab { self.duskLook(tab) }
        }
    }

    /// The camera and the microphone: as decided for the site, or asked.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        let site = URL(string: "\(origin.protocol)://\(origin.host)")
        let prefs = Sites.shared.prefs(site)
        let asked: [Choice]
        switch type {
        case .camera: asked = [prefs.camera ?? .ask]
        case .microphone: asked = [prefs.microphone ?? .ask]
        default: asked = [prefs.camera ?? .ask, prefs.microphone ?? .ask]
        }
        if asked.contains(.deny) {
            decisionHandler(.deny)
        } else if asked.allSatisfy({ $0 == .allow }) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }

    /// What a page can't show is a download.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let attachment = (response.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        decisionHandler(response.canShowMIMEType && !attachment ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        Downloads.shared.take(download, from: self)
        // A tab that only ever held the download has nothing to show: it
        // goes, and the page that offered the file is in front again.
        if let tab = tabs.first(where: { $0.web === webView }), webView.backForwardList.currentItem == nil {
            close(tab)
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        Downloads.shared.take(download, from: self)
    }

    /// Holding a link: open it in a new tab here or behind, copy it, share it.
    func webView(
        _ webView: WKWebView,
        contextMenuConfigurationForElement element: WKContextMenuElementInfo,
        completionHandler: @escaping @MainActor (UIContextMenuConfiguration?) -> Void
    ) {
        guard let url = element.linkURL else {
            completionHandler(nil)
            return
        }
        let opener = tabs.first { $0.web === webView }
        // No preview of our own: WebKit shows the page itself above the menu.
        let menu = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: String(localized: "Open in New Tab"), image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                    self?.open(url, private: opener?.isPrivate ?? false, behind: false)
                },
                UIAction(title: String(localized: "Open Behind"), image: UIImage(systemName: "square.on.square")) { [weak self] _ in
                    self?.open(url, private: opener?.isPrivate ?? false, behind: true)
                },
                UIAction(title: String(localized: "Copy Link"), image: UIImage(systemName: "link")) { _ in
                    UIPasteboard.general.url = url
                },
                UIAction(title: String(localized: "Share…"), image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    Present.share([url])
                },
            ])
        }
        completionHandler(menu)
    }

    /// The preview tapped: the link opens here.
    func webView(
        _ webView: WKWebView,
        contextMenuForElement element: WKContextMenuElementInfo,
        willCommitWithAnimator animator: UIContextMenuInteractionCommitAnimating
    ) {
        guard let url = element.linkURL else { return }
        animator.addCompletion { [weak webView] in
            webView?.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        let tab = tabs.first { $0.web === webView }
        tab?.reading = false
        tab?.failure = nil
        // See-through while the new page has nothing drawn yet (see Tab).
        webView.isOpaque = false
    }

    /// A page that couldn't be reached: said, with a way to try again.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(webView, error)
    }

    private func failed(_ webView: WKWebView, _ error: Error) {
        if !webView.isLoading { webView.isOpaque = true }
        let error = error as NSError
        // Stopped, replaced by another page, or handed to a download or an
        // app: not failures.
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain", [102, 204].contains(error.code) { return }
        guard let tab = tabs.first(where: { $0.web === webView }) else { return }
        let url = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? tab.address
        guard let url else { return }
        tab.failure = Tab.Failure(url: url, reason: Browser.reason(error))
    }

    private static func reason(_ error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else { return error.localizedDescription }
        switch error.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return String(localized: "You're offline.")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return String(localized: "This site can't be found. Check the address.")
        case NSURLErrorTimedOut:
            return String(localized: "The site took too long to answer.")
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid,
             NSURLErrorServerCertificateHasUnknownRoot:
            return String(localized: "The site's secure connection can't be trusted.")
        case NSURLErrorCannotConnectToHost:
            return String(localized: "The site isn't answering.")
        default:
            return error.localizedDescription
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Drawn: opaque again, so a page without a background of its own
        // stays white under its text, as it was made.
        webView.isOpaque = true
        guard let tab = tabs.first(where: { $0.web === webView }),
              let url = tab.address
        else { return }
        if !tab.isPrivate { history.record(url, title: tab.title) }
        Favicons.shared.fetch(for: tab)
        duskLook(tab)
        tab.readGround()
        // Again once the page is built: a page can set its own text size.
        apply(Sites.shared.prefs(url), to: tab)
    }

    /// A link asking for a new window gets a new tab — a real one, built on
    /// the configuration WebKit hands over, so the page that opened it can
    /// still talk to it ("Sign in with…" windows need `window.opener`).
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // A full-size window a script opens onto another site, from a tap
        // on anything (the "click anywhere" ads of streaming and download
        // sites), is refused while Shield is on for the opener's site. A
        // real link (target=_blank), a form, a sized window (Sign in with…),
        // a blank one the page writes into, and anything on the opener's own
        // site still open as they always did.
        let openerHost = webView.url?.host()?.lowercased()
        if Shield.shared.enabled, !Shield.shared.isPaused(on: openerHost), Browser.popUnder(action, windowFeatures, from: webView.url) {
            // Refused, but not lost: the toast offers it, to open in a tab
            // of its own, as the Mac's blocked-window sign does. A button
            // opening a restaurant's menu on another host was refused at
            // every tap with no way through (mail, 1 Dec).
            let url = action.request.url
            let isPrivate = tabs.first { $0.web === webView }?.isPrivate ?? false
            say(String(localized: "Pop-up blocked"), action: url.map { url in
                { [weak self] in self?.open(url, private: isPrivate, behind: false) }
            })
            return nil
        }
        // The child must not share the opener's content controller: closing
        // the child would strip the opener's scripts (the Mac learned this).
        configuration.userContentController = WKUserContentController()
        // A window opened from a private tab is private too: it shares the
        // opener's store, which WebKit has already put in the configuration.
        let opener = tabs.first { $0.web === webView }
        let tab = Tab(configuration: configuration, isPrivate: opener?.isPrivate ?? false)
        active?.capture()
        // Next to the tab it came from, as a link opened from the menu is.
        prepare(tab)
        let here = opener.flatMap { o in tabs.firstIndex { $0 === o } }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: min(here, tabs.count))
        activeID = tab.id
        chrome.unfold(animated: false)
        return tab.web
    }

    /// A window a script opens, full size, onto a site other than the
    /// opener's: what an ad that takes over a tap looks like.
    static func popUnder(_ action: WKNavigationAction, _ features: WKWindowFeatures, from opener: URL?) -> Bool {
        if action.navigationType == .linkActivated || action.navigationType == .formSubmitted { return false }
        if features.width != nil || features.height != nil { return false }
        guard let target = action.request.url, let scheme = target.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let there = target.host()?.lowercased()
        else { return false }
        guard let here = opener?.host()?.lowercased() else { return false }
        // Signing in or paying somewhere else, in a window of its own, is
        // what such windows are for.
        let path = target.path().lowercased()
        let signing = ["accounts.", "login.", "auth.", "appleid.", "id.", "signin.", "sso."].contains { there.hasPrefix($0) }
            || ["oauth", "authorize", "/login", "/signin", "/sso", "/auth"].contains { path.contains($0) }
            || ["paypal.com", "stripe.com", "apple.com", "google.com", "microsoftonline.com", "live.com"].contains { site(there) == $0 }
        if signing { return false }
        // A document (a menu, a timetable, a form as a PDF) is what the
        // page's button was for: ads lead to pages, not files.
        let documents = ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "rtf", "pages", "numbers", "key", "epub"]
        if documents.contains(target.pathExtension.lowercased()) { return false }
        return site(here) != site(there)
    }

    /// A host's site, near enough: its last two labels, or three under a
    /// two-letter country's second level (bbc.co.uk, not co.uk).
    static func site(_ host: String) -> String {
        let labels = host.split(separator: ".")
        guard labels.count > 2 else { return host }
        let second = labels[labels.count - 2]
        let keep = labels.last!.count == 2 && ["co", "com", "org", "net", "ac", "gov", "edu", "ne", "or"].contains(second) ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }

    /// A page closing the window it opened.
    func webViewDidClose(_ webView: WKWebView) {
        guard let tab = tabs.first(where: { $0.web === webView }) else { return }
        close(tab)
    }

    // MARK: - alert, confirm, prompt

    /// What a page asks with alert(), confirm() and prompt(). Left to
    /// itself WebKit takes each one as cancelled: the alert never showed,
    /// confirm() was always false (a site's "Delete this?" did nothing) and
    /// prompt() empty. The Mac answers them the same way (Dialogs.swift).
    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        ask(webView, message, from: frame) { _, _ in completionHandler() }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        ask(webView, message, from: frame, cancel: true) { ok, _ in completionHandler(ok) }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        ask(webView, prompt, from: frame, cancel: true, text: defaultText ?? "") { ok, typed in
            completionHandler(ok ? typed ?? "" : nil)
        }
    }

    /// Asked over the page in front only: one from a tab behind it or a
    /// peek would pass for the page you're looking at, so it's answered as
    /// dismissed at once. So is a page asking again the moment it's
    /// answered, past the third time: an alert in a loop kept the pill out
    /// of reach, and the tab couldn't be closed. It may ask again once it
    /// has let a second go by. Nor is anything asked over a private page
    /// locked behind Face ID: the site's name and its words would show over
    /// the lock.
    private func ask(
        _ webView: WKWebView, _ message: String, from frame: WKFrameInfo,
        cancel: Bool = false, text: String? = nil, reply: @escaping (Bool, String?) -> Void
    ) {
        let page = ObjectIdentifier(webView)
        let inARow = inARow(page)
        guard active?.web === webView, !frontLocked, inARow <= 3 else {
            if inARow > 3 { questions = (page, Date(), inARow) }
            reply(false, nil)
            return
        }
        question = Present.ask(message, from: frame, cancel: cancel, text: text) { [weak self] ok, typed in
            self?.questions = (page, Date(), inARow)
            reply(ok, typed)
        }
    }

    /// How many the page has asked in a row, this one counted: each asked
    /// less than a second after the one before was answered.
    private func inARow(_ page: ObjectIdentifier) -> Int {
        guard let last = questions, last.page == page, Date().timeIntervalSince(last.at) < 1 else { return 1 }
        return last.inARow + 1
    }

    /// The page in front is a private one, locked behind Face ID.
    var frontLocked: Bool { locked && active?.isPrivate == true }

    // MARK: - a site's own sign-in

    /// A site behind a name and a password (HTTP Basic, Digest, NTLM): a
    /// staging server, a router. Left to WebKit, it went on without one and
    /// only the site's refusal showed, with no way in. Asked as the Mac asks
    /// it (Dialogs.swift): one wrong answer gets another go, the second is
    /// taken as "not for me". Kept for the session, not remembered: a
    /// private tab's with the private cookies, gone when the last private
    /// tab closes (Web.privateStore). Every other challenge, a
    /// certificate's above all, stays WebKit's own.
    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest,
               NSURLAuthenticationMethodNTLM].contains(space.authenticationMethod), !space.isProxy() else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // Only the page in front asks, as with alert(): a tab behind asking
        // would pass for the page you're looking at. And only its own server:
        // a picture or a frame from another one would ask in the page's name,
        // so it goes without, as Chrome and Firefox have it.
        // Cancelled, it counts in the page's questions in a row, as alert()
        // does: a page sending you back to its sign-in after every Cancel
        // kept the pill out of reach. A wrong password doesn't, and keeps its
        // second go. Nothing is asked over a locked private tab either.
        let page = webView.url?.host(percentEncoded: false)?.lowercased()
        let asker = ObjectIdentifier(webView)
        let inARow = challenge.previousFailureCount > 0 ? 1 : inARow(asker)
        guard active?.web === webView, page == space.host.lowercased(), !frontLocked, inARow <= 3,
              challenge.previousFailureCount < 2 else {
            if inARow > 3 { questions = (asker, Date(), inARow) }
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        question = Present.signIn(challenge) { [weak self] credential in
            self?.questions = credential == nil ? (asker, Date(), inARow) : nil
            completionHandler(credential == nil ? .cancelAuthenticationChallenge : .useCredential, credential)
        }
    }
}

/// The pill's fold: 0 open, 1 folded down to the site's name.
@MainActor
final class Chrome: ObservableObject {
    @Published private(set) var fold: CGFloat = 0 {
        didSet { if fold != oldValue { moved?() } }
    }
    /// Where the fold came to rest: folded or open. Pages are told only
    /// when it settles, so a fixed button doesn't jitter with every scroll.
    private(set) var folded = false {
        didSet { if folded != oldValue { settled?() } }
    }
    var settled: (() -> Void)?
    /// Told whenever the fold changes, for what the page is told it covers.
    var moved: (() -> Void)?

    /// How far a page has to travel to fold the pill all the way.
    private let travel: CGFloat = 44

    func follow(_ event: Scrolled) {
        switch event {
        case .by(let delta):
            let next = min(1, max(0, fold + delta / travel))
            if next != fold { fold = next }
        case .top:
            unfold(animated: true)
        case .rest:
            let target: CGFloat = fold > 0.5 ? 1 : 0
            folded = target == 1
            guard target != fold else { return }
            withAnimation(Motion.settle) { fold = target }
        }
    }

    func unfold(animated: Bool) {
        folded = false
        guard fold != 0 else { return }
        if animated {
            withAnimation(Motion.settle) { fold = 0 }
        } else {
            fold = 0
        }
    }
}

enum Session {
    struct Entry: Codable {
        var url: String
        var title: String
        var pin: String?
        /// The name of its picture on disk.
        var key: String?
        /// When it was last the one in front.
        var seen: Date? = nil
        /// A pin's id, the page it was pinned at, its name: the Mac's.
        var pinID: UUID? = nil
        var home: String? = nil
        var pinName: String? = nil
        /// Its back and forward pages, as WebKit keeps them: so a tab
        /// brought back after iOS closed Search still goes back.
        var history: Data? = nil
    }

    struct Shape: Codable {
        var tabs: [Entry]
        var active: Int
    }

    private static var file: URL { Store.file("session.json") }

    static func read() -> Shape {
        guard let data = try? Data(contentsOf: file),
              let shape = try? JSONDecoder().decode(Shape.self, from: data)
        else { return Shape(tabs: [], active: 0) }
        return shape
    }

    private static var closedFile: URL { Store.file("closed.json") }

    static func readClosed() -> [Entry] {
        guard let data = try? Data(contentsOf: closedFile),
              let list = try? JSONDecoder().decode([Entry].self, from: data)
        else { return [] }
        return list
    }

    static func writeClosed(_ list: [Entry]) {
        let file = closedFile
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(list) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }

    static func write(_ shape: Shape) {
        let file = Session.file
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(shape) else { return }
            try? data.write(to: file, options: .atomic)
        }
    }
}


/// A web link held on a page: found under the finger, then handed on to be
/// peeked. iOS's own link menu is kept off web links (see the page's style),
/// so this is the only thing a hold on one does.
final class Peeker: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
    private let found: (URL) -> Void

    init(found: @escaping (URL) -> Void) {
        self.found = found
        super.init(target: nil, action: nil)
        minimumPressDuration = 0.4
        delegate = self
        addTarget(self, action: #selector(held))
    }

    @objc private func held() {
        guard state == .began, let web = view as? WKWebView else { return }
        let scroll = web.scrollView
        let at = location(in: scroll)
        let zoom = max(0.01, scroll.zoomScale)
        let x = at.x / zoom, y = at.y / zoom
        let probe = """
        (function (x, y) {
          var e = document.elementFromPoint(x - window.scrollX, y - window.scrollY);
          var a = e && e.closest && e.closest('a[href]');
          return a && /^https?:/.test(a.href) ? a.href : null;
        })(\(x), \(y))
        """
        web.evaluateJavaScript(probe) { [found] result, _ in
            guard let raw = result as? String, let url = URL(string: raw) else { return }
            found(url)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

private extension Optional where Wrapped == [UIGestureRecognizer] {
    var orEmpty: [UIGestureRecognizer] { self ?? [] }
}
