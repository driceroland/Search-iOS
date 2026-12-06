import SwiftUI

// A page, and a pill at the bottom. Everything else is summoned and put away,
// and everything that moves goes where the finger takes it.

@main
struct SearchApp: App {
    @UIApplicationDelegateAdaptor(Shortcuts.self) private var shortcuts
    @StateObject private var browser = Browser()
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let number = Mock.screen {
                MockScreen(number: number)
            } else {
                Shell(browser: browser)
                    // The iPhone turned light or dark: pages follow (Dusk).
                    .modifier(SchemeWatch())
            }
            #else
            Shell(browser: browser)
                .modifier(SchemeWatch())
            #endif
        }
        .onChange(of: prefs.look, initial: true) { _, look in
            // The window may not be there yet on the first pass: once more after.
            look.apply()
            DispatchQueue.main.async { look.apply(); Dusk.shared.relook() }
        }
        .onChange(of: phase) { _, now in
            if now == .active { prefs.look.apply() }
            if now == .background {
                browser.rest()
                browser.lock()
            }
            if now == .active {
                browser.askToUnlock()
                Sync.shared.refresh()
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var sync = Sync.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var wallpaper = Wallpaper.shared

    /// New tab in front with a wallpaper chosen: the picture behind it.
    private var papered: Bool {
        wallpaper.image != nil && browser.editing && browser.active?.isBlank == true
            && browser.typed.isEmpty && !browser.showingTabs
    }

    /// Another device has tabs open: a button for them by the thumb over
    /// the tabs, not three taps down a menu (Arc showed them as plainly).
    private var othersOpen: Bool {
        prefs.sync && !browser.privateView && sync.others.values.contains { !$0.tabs.isEmpty }
    }

    @Namespace private var space
    @StateObject private var keyboard = Keyboard()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var systemScheme

    /// How far the pages are walked sideways, in points.
    @State private var walk: CGFloat = 0
    /// How far the grabbed page is dragged vertically, in points.
    @State private var dragY: CGFloat = 0
    /// A walk let go of and on its way; the pill waits for it.
    @State private var landing = false
    /// How far the sheet of tabs is up: 0 down, 1 up.
    @State private var lift: CGFloat = 0
    /// How far a finger goes to bring the tabs all the way: short, so the
    /// page is in its card well before the thumb reaches the middle.
    private let travel: CGFloat = 200
    /// The page, as a picture, while it's walked or shrunk for the sheet:
    /// the web view itself stays where it is, at its size, untouched.
    @State private var frozen: UIImage?
    /// Asked for and on its way: the page's picture takes a frame or two.
    @State private var freezing = false
    /// How far the finger had gone when the picture arrived: the motion
    /// starts from there, so nothing leaps when the picture takes over.
    @State private var walkFrom: CGFloat = 0
    @State private var liftFrom: CGFloat = 0
    /// A finger is walking or lifting the page.
    @State private var dragging = false
    /// The tabs are on their way, up or down, let go of: the page stays
    /// in the air until they land, whatever `lift` already says.
    @State private var moving = false
    /// Where each card's picture rests on screen once the sheet is up.
    /// Kept out of SwiftUI's sight: cards moving with the page report where
    /// they are on every frame, and each report redrew the whole screen.
    @State private var cardFrames = Frames()
    /// Which tab the frozen picture is of.
    @State private var frozenID: Tab.ID?
    /// UIKit-backed Safari stage for Large Cards.
    @State private var stageController = SafariStageController()
    @State private var stageActive = false
    @State private var stageHeading: String?
    /// The first launch's three screens.
    @State private var welcoming = !Prefs.shared.welcomed
    /// For testers, once the App Store has Search: the official one is out.
    @State private var official = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
            // The page has the whole width, a Duo's camera column included:
            // the clock is put away so the page runs under it (testers asked;
            // Lens does the same), while Back and Tabs stay along the bottom.
            let rail = browser.rail
            let pageWidth = width
            let pageX: CGFloat = 0
            let page = CGSize(width: pageWidth, height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                // Behind the pages: a grey, not black, so the clock can still
                // be read when the page steps back for the sheet.
                Palette.backdrop.ignoresSafeArea()

                deck(width: pageWidth, top: geo.safeAreaInsets.top)
                    .frame(width: width)
                    .zIndex(dragging && !browser.showingTabs ? 2 : 0)

                // The dim, the pill and the field are always there, shown and
                // hidden by opacity rather than put in and taken out: a view
                // taken out mid-change was leaving in one frame.
                Palette.ground.opacity(0.74)
                    .ignoresSafeArea()
                    .onTapGesture { browser.dismiss() }
                    .opacity(browser.editing ? 1 : 0)
                    .allowsHitTesting(browser.editing)

                // The cards and the pins, under the page as it shrinks.
                sheet(.tabs, size: CGSize(width: width, height: geo.size.height), screen: page, pageX: pageX)
                    .animation(useSafariStage ? (still ? Motion.quick : Motion.settle) : nil, value: browser.showingTabs)
                    .zIndex(stageLayout == .list ? 1 : 0)

                if useSafariStage {
                    let rise: CGFloat = !rail.on && browser.safe.top > 70 ? browser.safe.top - 26 : 0
                    let topRoom: CGFloat = rail.on ? 12 : 56 - rise
                    let pinRows = CGFloat(Sheet.rows(of: browser.tabs.filter { $0.pin != nil }).count)
                    let pinsTall: CGFloat = pinRows == 0 ? 0 : 10 + min(pinRows * 50 + (pinRows - 1) * 6, Sheet.pinsMost)
                    let footRoom: CGFloat = pinsTall + 10 + Metrics.pill + 8
                    let padL: CGFloat = rail.on && rail.leading ? rail.width + 6 : 14
                    let padR: CGFloat = rail.on && !rail.leading ? rail.width + 6 : 14
                    Color.clear
                        .overlay {
                            SafariStage(
                                tabs: browser.tabs.filter { $0.pin == nil && $0.isPrivate == browser.privateView },
                                activeID: browser.activeID,
                                showingTabs: browser.showingTabs,
                                locked: browser.locked,
                                layout: stageLayout,
                                topInset: geo.safeAreaInsets.top,
                                bottomInset: geo.safeAreaInsets.bottom,
                                topRoom: topRoom,
                                footRoom: footRoom,
                                padL: padL,
                                padR: padR,
                                controller: stageController,
                                onActiveChange: { active in stageActive = active },
                                onHeadingChange: { next in stageHeading = next },
                                onShowingTabsChange: { open, _ in
                                    if browser.showingTabs != open {
                                        withAnimation(still ? Motion.quick : Motion.settle) {
                                            browser.showingTabs = open
                                        }
                                    }
                                },
                                onSelectTab: { tab in browser.select(tab) },
                                onNewTab: { browser.newTab(private: browser.privateView) },
                                onCloseTab: { tab in browser.close(tab) }
                            )
                            .frame(width: page.width, height: page.height)
                            .ignoresSafeArea()
                        }
                        .allowsHitTesting(browser.showingTabs && stageLayout != .list)
                        .opacity(browser.editing ? 0 : 1)
                        .zIndex(stageLayout == .list && !stageActive ? 0 : 2)
                }

                // The page on its way into its card, or out of it: over the
                // cards, so it lands on one rather than behind it. Laid over
                // a clear view the stack's size: as tall as the whole screen
                // in the stack, it made the stack taller and pushed
                // everything down by as much.
                Color.clear
                    .overlay {
                        // Always there while tabs are cards, and shown or
                        // hidden at once: put in as it moved, it arrived
                        // already landed.
                        if let target = zoomTarget {
                            Zoom(
                                image: frozen, tint: browser.active?.behindClock, top: geo.safeAreaInsets.top,
                                progress: max(0, lift),
                                walk: walk,
                                dragY: dragY,
                                screen: page,
                                x0: pageX,
                                target: target,
                                tab: browser.active,
                                nameAbove: Prefs.shared.tabDeck
                            )
                            .opacity(zoomShown ? 1 : 0)
                            .animation(nil, value: zoomShown)
                            .ignoresSafeArea()
                        }
                    }
                    .allowsHitTesting(false)
                    .zIndex(2)

                // The page fades into a blur toward the bottom edge, under
                // the pill, the way iOS's own bars sit on what scrolls. Over
                // the page on its way, not under it: under it, it came back
                // all at once when the live page took the picture's place.
                // Gone in the first steps out, back in the last steps home.
                Color.clear
                    .overlay(alignment: .bottom) {
                        Group {
                            if let tab = browser.active { PageFade(tab: tab) } else { Fade() }
                        }
                        .modifier(FoldingHeight(chrome: browser.chrome, safe: geo.safeAreaInsets.bottom))
                    }
                    .opacity(useSafariStage ? (stageActive || browser.showingTabs ? 0 : 1) : Double(max(0, 1 - min(1, lift) * 5)))
                    .animation(useSafariStage ? Motion.quick : nil, value: stageActive || browser.showingTabs)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                    .zIndex(3)

                // The buttons along the top, coming down over the page.
                sheet(.chrome, size: CGSize(width: width, height: geo.size.height), screen: page, pageX: pageX)
                    .animation(useSafariStage ? (still ? Motion.quick : Motion.settle) : nil, value: browser.showingTabs)
                    .zIndex(3)

                // Over everything, and the same thing on a page and over the
                // tabs: where you are becomes New tab, Back leaves by the
                // side, Tabs becomes Bookmarks. Never put away and brought
                // back: it changes where it stands.
                if let tab = browser.active {
                    Pill(
                        tab: tab,
                        chrome: browser.chrome,
                        count: browser.tabs.count,
                        heading: useSafariStage ? stageHeading : heading(width: width),
                        space: space,
                        type: { withAnimation(still ? Motion.quick : keyboard.curve) { browser.edit() } },
                        tabs: { Feel.tick(); browser.showingTabs = true },
                        hold: { withAnimation(Motion.settle) { browser.holding = true } },
                        closeAll: { browser.askingCloseAll = true },
                        grab: { moved in
                            if useSafariStage { stageController.grab(moved) } else { grabbing(moved, width: width) }
                        },
                        grabbed: { moved, speed in
                            if useSafariStage { stageController.grabbed(moved, speed: speed) } else { grabbed(moved, speed: speed, width: width) }
                        },
                        source: !browser.editing,
                        morph: useSafariStage ? (browser.showingTabs ? 1 : 0) : max(0, min(1, lift)),
                        over: browser.showingTabs,
                        newTab: { Feel.tick(); browser.newTab(private: browser.privateView) },
                        newPrivate: browser.privateView,
                        newKind: { browser.newTab(private: $0) },
                        bookmarks: { browser.showingBookmarks = true },
                        others: othersOpen ? { Feel.tick(); browser.showingOthers = true } : nil,
                        fire: { browser.askingFire = true }
                    )
                    .modifier(HideOnScroll(chrome: browser.chrome, over: browser.showingTabs))
                    .opacity(browser.finding || browser.editing || browser.zapping != nil ? 0 : 1)
                    .zIndex(4)
                    // Free as soon as it's on its way back: a thumb that came
                    // straight back for the tabs found it deaf until the
                    // page had quite finished landing. Over the tabs at
                    // once too, so two quick taps on Tabs open a new one.
                    .allowsHitTesting(!landing && !browser.holding && !browser.finding && !browser.editing && browser.zapping == nil)
                }

                // Hide Elements: its own bar where the pill was, until Done.
                if let zap = browser.zapping {
                    ZapBar(browser: browser, zap: zap)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Always there, shown by scale and opacity: put in and taken
                // out, it arrived animated and left in one frame.
                if let tab = browser.active {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .onTapGesture { withAnimation(Motion.settle) { browser.holding = false } }
                        .allowsHitTesting(browser.holding)
                    // Laid over a clear view the stack's size: in the stack
                    // itself, a menu taller than the screen (an open Duo,
                    // 669 points high) made the stack taller, and the pill
                    // sank under the home bar.
                    Color.clear
                        .overlay(alignment: .bottom) {
                            Held(browser: browser, tab: tab) {
                                withAnimation(Motion.settle) { browser.holding = false }
                            }
                            .padding(.bottom, Metrics.pill + 18)
                            .scaleEffect(browser.holding ? 1 : 0.9, anchor: .bottom)
                            .opacity(browser.holding ? 1 : 0)
                            .allowsHitTesting(browser.holding)
                            .accessibilityHidden(!browser.holding)
                        }
                }

                // New tab's own picture, if one was chosen: under the field
                // only, over the page landing from the tabs (under it, the
                // landing page hid it for a moment). It fades as the first
                // letter is typed, for the suggestions.
                if let image = wallpaper.image {
                    WallpaperLayer(image: image)
                        .opacity(papered ? 1 : 0)
                        .animation(Motion.quick, value: papered)
                }

                // Laid over a clear view the stack's size: a tall keyboard
                // offset during a Duo panel switch must not stretch the root
                // stack and push the pill off screen.
                Color.clear
                    .overlay(alignment: .bottom) {
                        Field(browser: browser, space: space)
                            // White words over a wallpaper, whatever the look.
                            .environment(\.colorScheme, papered ? .dark : systemScheme)
                            .environment(\.papered, papered)
                            // Above the keyboard, by the keyboard's own measure:
                            // this view ignores it, so nothing else moves when
                            // it comes and goes.
                            .padding(.bottom, max(0, keyboard.height - geo.safeAreaInsets.bottom))
                            .opacity(browser.editing ? 1 : 0)
                            .allowsHitTesting(browser.editing)
                            .accessibilityHidden(!browser.editing)
                    }

                // A download under way, or just arrived: a round button
                // over Tabs, by the thumb, there only while it matters.
                DownloadButton()
                    .padding(.trailing, 18)
                    .padding(.bottom, Metrics.pill + 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .opacity(browser.editing || browser.showingTabs || browser.holding || browser.finding || browser.zapping != nil ? 0 : 1)
                    .allowsHitTesting(browser.zapping == nil)
                    .animation(Motion.quick, value: browser.showingTabs)

                // A link held: its page in a card over this one.
                if let peek = browser.peek {
                    PeekView(browser: browser, peek: peek)
                        .zIndex(5)
                }

                if let words = browser.toast {
                    let offers = browser.toastAction != nil
                    HStack(spacing: 10) {
                        Text(words)
                        if offers {
                            Text("Open").fontWeight(.semibold)
                        }
                    }
                    .font(.scaled(13))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(Glass(shape: Capsule()))
                    .contentShape(Capsule())
                    .onTapGesture { browser.takeToast() }
                    .accessibilityAddTraits(offers ? .isButton : [])
                    .padding(.bottom, Metrics.pill + 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(offers)
                }
            }
            // The whole width, the camera's column included: what sits in
            // it (the tabs screen's column) is placed there by hand. Left to
            // the safe area, the page (wider than it) pushed everything aside
            // and left a grey strip at the other edge.
            .ignoresSafeArea(.container, edges: .horizontal)
            // On a Duo with a vertical bar at the side, the clock and battery
            // are put away. Driven from the system's own toolbar edge rather
            // than the safe area: unfolding zeroed the side inset, which
            // brought the bar back, which restored the inset, freezing the
            // app until the 5-second watchdog killed it.
            .modifier(DuoStatusBar(fallback: rail.on) { browser.markFoldable() })
            // The pill becomes the field, and the field the pill, on the
            // keyboard's curve and in its time.
            .animation(still ? Motion.quick : keyboard.curve, value: browser.editing)
        }
        // Nothing here makes room for the keyboard by itself: the field
        // follows it (above), and the pill stays under it, as Safari's does,
        // when a page's own form raises it.
        .ignoresSafeArea(.keyboard)
        .onChange(of: useSafariStage) { _, on in
            if !on {
                stageActive = false
                stageHeading = nil
            }
        }
        .onChange(of: browser.showingTabs) { _, open in
            if useSafariStage { return }
            let target: CGFloat = open ? 1 : 0
            // The last tab closed: the fresh one grows from where its card was.
            if !open, let took = browser.tookPlace {
                browser.tookPlace = nil
                if cardFrames.rects[took.new] == nil { cardFrames.rects[took.new] = cardFrames.rects[took.old] }
            }
            guard lift != target else { return }
            let go = {
                moving = true
                // Up: done once it looks done. Waiting for the spring to be
                // quite removed kept the page's picture over its card (and
                // the card's cross under it) for a second or more on a
                // busy phone. Down: to the end, as the live page takes over.
                withAnimation(still ? Motion.quick : Self.landing,
                              completionCriteria: open ? .logicallyComplete : .removed) { lift = target } completion: {
                    moving = false
                    thaw()
                }
            }
            if open, lift == 0 {
                freeze(then: go)
            } else if !open, frozen != nil, let tab = browser.active, frozenID != tab.id {
                // Another card was picked: it's that page that grows out of
                // its card, from the picture it has.
                frozen = tab.isBlank ? UIImage() : (tab.snapshot ?? UIImage())
                frozenID = tab.id
                go()
            } else if !open, frozen != nil, let tab = browser.active, let image = tab.now() {
                // The page went on living under its picture (a carousel, a
                // video): pictured again, at once, so the live page takes
                // over from what it really looks like now. WebKit's own
                // picture took long enough, now and then, to be felt.
                frozen = image
                go()
            } else {
                go()
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { browser.safe = $0 }
        // Hide Elements ends when its page is left behind.
        .onChange(of: browser.activeID) { _, _ in browser.stopZap() }
        .onChange(of: browser.showingTabs) { _, open in if open { browser.stopZap() } }
        .onChange(of: browser.editing) { _, on in if on { browser.stopZap() } }
        .onChange(of: browser.activeID, initial: true) { _, _ in
            guard !browser.showingTabs else { return }
            browser.privateView = browser.active?.isPrivate ?? false
        }
        // A link from another app (Search as the default browser): the page,
        // in front, whatever was showing over it.
        .onOpenURL { url in
            browser.settings = false
            browser.showingBookmarks = false
            browser.showingOthers = false
            browser.siteSheet = false
            if welcoming {
                Prefs.shared.welcomed = true
                welcoming = false
            }
            browser.open(url)
        }
        .onContinueUserActivity(Handoff.browsing) { activity in
            if let url = Handoff.address(in: activity) { browser.open(url) }
        }
        .sheet(isPresented: $browser.settings) {
            Settings(browser: browser)
                .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $welcoming) {
            Welcome {
                Prefs.shared.welcomed = true
                welcoming = false
                if browser.active?.isBlank == true { browser.editing = true }
            }
            .onAppear { browser.editing = false }
        }
        .task(id: welcoming) {
            guard !welcoming, await Official.due() else { return }
            official = true
        }
        .sheet(isPresented: $official, onDismiss: { Official.seen = true }) {
            OfficialNotice {
                Official.seen = true
                official = false
            }
            .presentationDetents([.height(500)])
            .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $browser.showingBookmarks) {
            BookmarksView(browser: browser)
        }
        .sheet(isPresented: $browser.showingOthers) {
            OtherTabs(browser: browser)
        }
        .sheet(isPresented: $browser.siteSheet) {
            if let tab = browser.active {
                SiteSheet(browser: browser, tab: tab)
            }
        }
        .confirmationDialog(
            "Close every tab and clear history and website data? Pins stay. You'll be signed out of every site.",
            isPresented: $browser.askingFire, titleVisibility: .visible
        ) {
            Button("Clear Everything", role: .destructive) {
                Feel.done()
                withAnimation(Motion.settle) { browser.burn() }
                browser.say(String(localized: "Everything cleared"))
            }
        }
        .confirmationDialog(
            closeAllTitle, isPresented: $browser.askingCloseAll, titleVisibility: .visible
        ) {
            Button(closeAllButton, role: .destructive) {
                Feel.nudge()
                withAnimation(Motion.settle) { browser.closeAll() }
            }
        }
        .onAppear {
            Shortcuts.browser = browser
            Shortcuts.offerQuickActions()
            #if DEBUG
            // Test runs: `-open https://…` opens it, no typing needed.
            if let address = UserDefaults.standard.string(forKey: "open"), let url = URL(string: address) {
                browser.open(url)
            }
            // `-settings YES` opens Settings; `-look dark` then `-relook system`
            // switches the appearance while it's open, as a person would.
            // `-newtabs N` opens N new tabs, one every 3 seconds, as a person
            // tapping New tab would.
            let count = UserDefaults.standard.integer(forKey: "newtabs")
            for index in 0..<count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(index) * 3) { browser.newTab() }
            }
            // `-liftTo 0.5` stops the tabs coming up half way, to see a frame.
            let stop = UserDefaults.standard.double(forKey: "liftTo")
            if stop > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { freeze { lift = stop } }
            }
            // `-reader YES` turns Reader on once the page has loaded.
            if UserDefaults.standard.bool(forKey: "reader") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if let tab = browser.active { browser.read(tab) } }
                let down = UserDefaults.standard.integer(forKey: "scrollY")
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) { browser.active?.web.evaluateJavaScript("scrollTo(0,\(down))") }
            }
            // `-tabs YES` raises the tabs sheet once the page has drawn.
            if UserDefaults.standard.bool(forKey: "tabs") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { browser.showingTabs = true }
            }
            if UserDefaults.standard.bool(forKey: "settings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { browser.settings = true }
            }
            if let first = UserDefaults.standard.string(forKey: "look").flatMap(Look.init) {
                Prefs.shared.look = first
            }
            if let then = UserDefaults.standard.string(forKey: "relook").flatMap(Look.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { Prefs.shared.look = then }
            }
            #endif
            // Opened on an empty new tab: the field is up and ready at once,
            // the keyboard and New tab's sites with it, as after tapping it.
            // Before, the app opened on a blank screen and a tap or two
            // went by before anything could be typed (a tester).
            if !welcoming, browser.active?.isBlank == true, !browser.showingTabs {
                DispatchQueue.main.async { browser.editing = true }
            }
        }
    }

    /// Before iOS 26 WebKit can't be told what the pill covers, so a page's
    /// fixed menu at the bottom slid under it (TestFlight, iOS 18.7): there
    /// the page stops above the pill instead of running under it.
    static func pageFoot(_ safeBottom: CGFloat) -> CGFloat {
        if #available(iOS 26.0, *) { return 0 }
        return Metrics.foot(safeBottom)
    }

    private func sheet(_ layer: Sheet.Layer, size: CGSize, screen: CGSize, pageX: CGFloat) -> some View {
        Sheet(
            browser: browser,
            space: space,
            drag: { moved in lift = moved < 0 ? 1 + Self.give(-moved) / travel : 1 - moved / travel },
            dropped: { moved, speed in dropped(moved, speed: speed) },
            cardAt: { point in
                // The card's picture and the name under it.
                // Large cards: the topmost under the finger (the ones on
                // the right lie over the ones before them).
                Prefs.shared.tabDeck && Prefs.shared.tabCards
                    ? browser.tabs.last { tab in cardFrames.rects[tab.id].map { $0.insetBy(dx: 0, dy: -30).contains(point) } ?? false }?.id
                    : cardFrames.rects.first { $0.value.insetBy(dx: -4, dy: -4).offsetBy(dx: 0, dy: 15).union($0.value).contains(point) }?.key
            },
            grab: { id in
                // Pulled down from a card: that page grows out of it.
                guard let tab = browser.tabs.first(where: { $0.id == id }) else { return }
                browser.hold(tab)
                frozen = tab.isBlank ? UIImage() : (tab.snapshot ?? UIImage())
                frozenID = tab.id
            },
            lift: useSafariStage ? (browser.showingTabs ? 1 : 0) : lift,
            away: useSafariStage ? !browser.showingTabs : ((lift == 0 && !moving && !dragging) || (dragging && !browser.showingTabs)),
            frames: { id, rect in
                cardFrames.rects[id] = rect
            },
            zooming: (zoomShown || (dragging && !browser.showingTabs)) ? browser.activeID : nil,
            layer: layer,
            anchor: zoomTarget,
            screen: screen,
            pageX: pageX,
            hideCards: useSafariStage && stageLayout != .list
        )
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(browser.showingTabs)
        .accessibilityHidden(!browser.showingTabs)
    }

    private var stageLayout: StageLayout {
        !prefs.tabCards ? .list : prefs.tabDeck ? .deck : .grid
    }

    private var useSafariStage: Bool {
        browser.active?.pin == nil
    }

    /// The page is in the air, between the screen and its card (only once released or over the sheet).
    private var zoomShown: Bool {
        !useSafariStage && zoomTarget != nil && frozen != nil && (!dragging || browser.showingTabs) && (moving || (lift > 0.001 && lift < 0.999))
    }

    /// How the tabs land: no bounce, so the page settles on its card
    /// rather than past it and back.
    static let landing = Animation.spring(response: 0.38, dampingFraction: 1)

    private var zoomTarget: CGRect? {
        guard !useSafariStage, Prefs.shared.tabCards, let tab = browser.active, tab.pin == nil,
              tab.isPrivate == browser.privateView,
              let rect = cardFrames.rects[tab.id], rect.width > 10 else { return nil }
        return rect
    }

    private var loose: Int { browser.tabs.filter { $0.pin == nil }.count }
    private var closeAllTitle: String {
        browser.pinnedCount > 0 ? String(localized: "Close every tab but the pinned ones?") : String(localized: "Close every tab?")
    }
    private var closeAllButton: String { loose == 1 ? String(localized: "Close 1 Tab") : String(localized: "Close \(loose) Tabs") }

    // MARK: - the pages

    /// This page, and the one either side of it when walked. The page shrinks
    /// back into a card while the sheet is up, and while it is being walked,
    /// so the edge between two pages reads as an edge.
    private func deck(width: CGFloat, top: CGFloat) -> some View {
        // How far the nearest page is from filling the screen: nothing at
        // rest and nothing again once a walk has landed on the next one, so
        // the landed picture is already full size when the live page takes
        // its place.
        let reach = width + Metrics.gap
        let t = min(1, max(0, abs(walk) / max(1, reach)))
        let away = CGFloat(sin(Double.pi * Double(t)))
        // With cards, the page zooms into its own card (above the sheet):
        // here it only steps aside.
        let zooms = zoomTarget != nil
        let freeform = dragging && !browser.showingTabs
        let activeHandoff = zooms && !freeform && (lift > 0.001 || moving)
        let grabScale = 1 - 0.38 * min(1.05, lift)
        let scale = freeform ? grabScale : 1 - (zooms ? 0 : 0.08 * lift)
        let corner = freeform ? max(16 * away, 36 * min(1, lift)) : max(zooms ? 0 : 44 * lift, 16 * away)
        let edges: Edge.Set = .all
        return ZStack {
            // The live page, always at its full size. Hidden, not moved,
            // while its picture stands in for it.
            if let tab = browser.active {
                let stageHidesPage = useSafariStage && stageActive
                Page(tab: tab, top: top, covered: stageHidesPage || lift > 0.02 || browser.editing || frozen != nil, edges: edges, foot: Self.pageFoot(browser.safe.bottom))
                    .opacity(stageHidesPage || frozen != nil ? 0 : 1)
                    .overlay {
                        if browser.locked, tab.isPrivate { Locked(browser: browser) }
                    }
            }

            if frozen != nil, !useSafariStage {
                ZStack {
                    if walk < 0 {
                        Card(tab: browser.neighbour(1), top: top, edges: edges)
                            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                            .offset(x: width + Metrics.gap + walk)
                    }
                    if walk > 0 {
                        Card(tab: browser.neighbour(-1), top: top, edges: edges)
                            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                            .offset(x: -(width + Metrics.gap) + walk)
                    }
                    Still(image: frozen, tint: browser.active?.behindClock, top: top, band: max(0, 1 - lift * 4))
                        .overlay {
                            if browser.locked, browser.active?.isPrivate == true { Locked(browser: browser) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                        .offset(x: walk)
                        .opacity(activeHandoff ? 0 : 1)
                }
                .frame(width: width)
                .scaleEffect(scale, anchor: .center)
                .offset(y: freeform ? dragY * 0.55 : (zooms ? 0 : 54 * lift))
                .opacity(activeHandoff && abs(walk) < 1 ? 0 : 1)
            }
        }
        .frame(width: width)
        .overlay {
            Color.black
                .opacity(0.08 * lift)
                .ignoresSafeArea()
                .allowsHitTesting(lift > 0)
                .onTapGesture { browser.showingTabs = false }
        }
        .ignoresSafeArea(edges: edges)
    }

    /// The page in front becomes a picture, for as long as something moves it.
    /// The page in front becomes its picture, for as long as something
    /// moves it; `then` runs once the picture is in place. Until then the
    /// live page stays, still.
    private func freeze(then: (() -> Void)? = nil) {
        guard frozen == nil else { then?(); return }
        guard !freezing else { return }
        guard let tab = browser.active, !tab.isBlank else {
            frozen = UIImage()
            frozenID = browser.activeID
            then?()
            return
        }
        // Use an existing warm snapshot immediately so the first touch frame
        // never stalls on synchronous drawHierarchy; only rasterize live if
        // no snapshot exists yet.
        if let cached = tab.snapshot {
            frozen = cached
            frozenID = tab.id
            then?()
            tab.capture()
            return
        }
        if let image = tab.now() {
            frozen = image
            frozenID = tab.id
            then?()
            return
        }
        freezing = true
        tab.snap { image in
            freezing = false
            frozen = image ?? tab.snapshot ?? UIImage()
            if let image { tab.keep(image) }
            frozenID = tab.id
            then?()
            // A drag that ended before the picture came: nothing to move.
            if then == nil, !dragging { thaw() }
        }
    }

    /// Nothing moving any more: the live page again.
    private func thaw() {
        guard walk == 0, lift == 0, dragY == 0, !landing else { return }
        frozen = nil
        frozenID = nil
    }

    /// The site the pill names while a walk is far enough to land on another
    /// page.
    private func heading(width: CGFloat) -> String? {
        guard lift <= 0.3, abs(walk) > width * 0.33 else { return nil }
        if let there = browser.neighbour(walk < 0 ? 1 : -1) { return there.short }
        return walk < 0 ? "New tab" : nil
    }

    private func grabbing(_ moved: CGSize, width: CGFloat) {
        guard !landing else { return }
        let first = !dragging
        dragging = true
        if frozen == nil {
            freeze()
            guard frozen != nil else {
                walkFrom = moved.width
                liftFrom = moved.height
                return
            }
            walkFrom = 0
            liftFrom = 0
        } else if first {
            walkFrom = moved.width - walk
            liftFrom = moved.height - dragY
        }
        let dx = moved.width - walkFrom
        let reach = dx < 0 ? 1 : -1
        let open = browser.neighbour(reach) != nil || reach == 1
        let nextWalk = open ? dx : dx * 0.25
        let dy = moved.height - liftFrom
        let nextDragY = dy <= 0 ? dy : dy * 0.25
        let up = -dy
        let nextLift = up <= travel ? max(0, up / travel) : 1 + Self.give(up - travel) / travel
        let wasLift = lift > 0.3
        let nowLift = nextLift > 0.3
        let wasWalk = abs(walk) > width * 0.33 && !wasLift
        let nowWalk = abs(nextWalk) > width * 0.33 && !nowLift
        if wasLift != nowLift || wasWalk != nowWalk { Feel.cross() }
        walk = nextWalk
        dragY = nextDragY
        lift = nextLift
    }

    private func grabbed(_ moved: CGSize, speed: CGSize, width: CGFloat) {
        dragging = false
        guard !landing else { return }
        guard frozen != nil else {
            if lift != 0 { settle(open: false, speed: 0) }
            return
        }
        let dx = moved.width - walkFrom
        let reach = dx < 0 ? 1 : -1
        let there = browser.neighbour(reach)
        let open = there != nil || reach == 1
        let landingAt = dx + Motion.project(speed.width) * 0.35
        let flick = abs(speed.width) > 350 && abs(dx) > 20 && (speed.width < 0) == (dx < 0)
        let crossed = abs(landingAt) > width * 0.33 && (landingAt < 0) == (dx < 0)

        if Self.goes(lift, up: -speed.height, opening: true) {
            withAnimation(still ? Motion.quick : Motion.thrown(velocity: speed.width, distance: -walk)) {
                walk = 0
                dragY = 0
            }
            settle(open: true, speed: -speed.height)
            return
        }

        if open, crossed || flick {
            let end = CGFloat(-reach) * (width + Metrics.gap)
            landing = true
            withAnimation(still ? Motion.quick : Motion.thrown(velocity: speed.width, distance: end - walk)) {
                walk = end
                lift = 0
                dragY = 0
            } completion: {
                var now = Transaction()
                now.disablesAnimations = true
                withTransaction(now) {
                    if let there {
                        frozen = there.snapshot ?? UIImage()
                        frozenID = there.id
                        browser.select(there)
                    } else {
                        browser.newTab()
                        frozen = nil
                    }
                    Feel.land()
                    walk = 0
                    landing = false
                    if frozen != nil {
                        DispatchQueue.main.async { self.thaw() }
                    }
                }
            }
            return
        }

        withAnimation(still ? Motion.quick : Motion.thrown(velocity: speed.width, distance: -walk)) {
            walk = 0
            dragY = 0
        }
        settle(open: false, speed: -speed.height)
    }

    // MARK: - the sheet

    private func dropped(_ moved: CGFloat, speed: CGFloat) {
        settle(open: Self.goes(lift, up: -speed, opening: false), speed: -speed)
    }

    /// Whether a let-go lift ends open. A finger still moving says where it
    /// was going, however little it went; a finger at rest finishes what it
    /// began once it's a third of the way.
    static func goes(_ lift: CGFloat, up: CGFloat, opening: Bool) -> Bool {
        if up > 120 { return true }
        if up < -120 { return false }
        return opening ? lift > 0.3 : lift > 0.7
    }

    /// Past its resting place the sheet gives a few points, and no more.
    static func give(_ over: CGFloat) -> CGFloat {
        8 * (1 - exp(-over / 40))
    }

    /// Lets the sheet go, up or down, at the speed it was let go at.
    private func settle(open: Bool, speed: CGFloat) {
        let target: CGFloat = open ? 1 : 0
        // SwiftUI wants the speed as a share of what's left to travel.
        let rate = speed / travel
        let left = target - lift
        let share = abs(left) < 0.02 ? 0 : max(-8, min(8, rate / left))
        moving = true
        withAnimation(
            still ? Motion.quick : .interpolatingSpring(
                Spring(response: 0.38, dampingRatio: 1), initialVelocity: share
            ),
            completionCriteria: .logicallyComplete
        ) {
            lift = target
        } completion: {
            moving = false
            thaw()
        }
        if browser.showingTabs != open {
            // Felt as the tabs arrive, or the page is back: the end of the
            // move, not its start.
            DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0.12 : 0.26)) { Feel.land() }
            browser.showingTabs = open
        }
    }
}

/// Where each card's picture is on screen, by tab.
final class Frames {
    var rects: [Tab.ID: CGRect] = [:]
}

/// The blur under the pill, as tall as the pill's room: lower as the pill
/// folds while a page scrolls, so it takes less of the screen (testers
/// found it took too much).
private struct FoldingHeight: ViewModifier {
    @ObservedObject var chrome: Chrome
    let safe: CGFloat

    @ObservedObject private var prefs = Prefs.shared

    func body(content: Content) -> some View {
        let open = Metrics.foot(safe)
        // With the bar put away while scrolling, the blur goes down to the
        // home bar's own strip.
        let folded = prefs.hideBar ? safe + 6 : Metrics.footFolded(safe)
        content.frame(height: open - (open - folded) * chrome.fold)
    }
}

/// The bar put away while a page scrolls down (Settings › Hide the bar while
/// scrolling): it sinks and fades as it folds, and comes back on the way up
/// or at the top. Over the tabs it stays.
private struct HideOnScroll: ViewModifier {
    @ObservedObject var chrome: Chrome
    let over: Bool
    @ObservedObject private var prefs = Prefs.shared

    func body(content: Content) -> some View {
        let gone = prefs.hideBar && !over ? chrome.fold : 0
        content
            .offset(y: 24 * gone)
            .opacity(Double(1 - gone))
            .allowsHitTesting(gone < 0.9)
    }
}

/// Hides the clock and battery when a Duo shows a vertical bar at the side,
/// read from the system rather than the safe area so unfolding never loops
/// between hiding the bar and losing the side inset. Also watches for a hinge
/// so Duo pages can run the full width under the camera column.
private struct DuoStatusBar: ViewModifier {
    let fallback: Bool
    let onFoldable: () -> Void

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            content.modifier(RailStatusBar(onFoldable: onFoldable))
        } else {
            content.statusBarHidden(fallback)
        }
        #else
        content.statusBarHidden(fallback)
        #endif
    }
}

#if compiler(>=6.4)
@available(iOS 27.1, *)
private struct RailStatusBar: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var edge
    let onFoldable: () -> Void

    func body(content: Content) -> some View {
        content
            .statusBarHidden(edge != nil)
            .background(Hinge(onFoldable: onFoldable).allowsHitTesting(false))
    }
}

@available(iOS 27.1, *)
private struct Hinge: UIViewRepresentable {
    let onFoldable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFoldable: onFoldable) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        let interaction = UIHingeInteraction { [weak coordinator = context.coordinator] _, update in
            guard let hinge = update.hinge, hinge.status != .unknown else { return }
            DispatchQueue.main.async { coordinator?.onFoldable() }
        }
        view.addInteraction(interaction)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onFoldable = onFoldable
    }

    final class Coordinator {
        var onFoldable: () -> Void
        init(onFoldable: @escaping () -> Void) { self.onFoldable = onFoldable }
    }
}
#endif

