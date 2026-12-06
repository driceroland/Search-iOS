import SwiftUI
import WebKit

/// The one place a page is allowed to be. Tabs hand their web view over when
/// they become the live one and get it back untouched — no reload, no lost
/// scroll position.
///
/// The page runs under the status bar and under the pill; a band the page's
/// own colour sits behind the clock so the time stays readable.
struct Page: View {
    @ObservedObject var tab: Tab
    /// The status bar's height: the page ignores the safe area, so it is told.
    var top: CGFloat
    /// Something of the app's is over the top of the page (the sheet, the
    /// field): the clock goes back to the app's own colour.
    var covered = false
    /// Which safe area edges the page runs under: not the sides beside a
    /// Duo's rail, which keeps its own band.
    var edges: Edge.Set = .all
    /// What the page stops short of at the bottom (before iOS 26: the pill).
    var foot: CGFloat = 0
    @Environment(\.colorScheme) private var scheme

    /// What sits behind the clock: the page's theme-color, else its own
    /// background; nothing while a blank tab or an error page shows.
    private var behindClock: UIColor? {
        guard !covered, !tab.isBlank, tab.failure == nil else { return nil }
        // Beside a Duo's rail the clock sits on the rail, not on the page.
        return edges == .all ? tab.behindClock : tab.railColour
    }

    private var statusKey: String {
        "\(behindClock.map { "\($0)" } ?? "none")|\(scheme == .dark)"
    }

    var body: some View {
        ZStack(alignment: .top) {
            WebStage(page: tab.isBlank ? nil : tab.web, foot: foot)
                .background(Palette.ground)
                .ignoresSafeArea(edges: edges)
            Band(tint: tab.isBlank || tab.failure != nil ? nil : tab.behindClock, height: top)
        }
        .overlay {
            if let failure = tab.failure { Failed(tab: tab, failure: failure) }
        }
        .overlay(alignment: .top) {
            // Pull to refresh, said: an arrow that turns as the page is
            // pulled, and stands when letting go will reload.
            if tab.pull > 0 {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .rotationEffect(.degrees(Double(tab.pull) * 270))
                    .frame(width: 36, height: 36)
                    .glass(Circle(), else: Palette.wash)
                    .opacity(Double(min(1, tab.pull * 1.5)))
                    .scaleEffect(tab.pull >= 1 ? 1.1 : 0.8 + 0.2 * tab.pull)
                    .padding(.top, top + 10)
                    .animation(Motion.quick, value: tab.pull >= 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if tab.waking {
                Card(tab: tab, top: top)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: tab.waking)
        .onChange(of: statusKey, initial: true) { _, _ in
            StatusBar.follow(behindClock, scheme: scheme == .dark ? .dark : .light)
        }
        .onDisappear { StatusBar.follow(nil, scheme: scheme == .dark ? .dark : .light) }
    }
}

/// What a page looked like when it was last on screen: for walking past it,
/// and for a tab that hasn't been shown since launch.
struct Card: View {
    var tab: Tab?
    var top: CGFloat
    var edges: Edge.Set = .all

    var body: some View {
        ZStack {
            Palette.ground
            if let image = tab?.snapshot {
                // Laid over the ground, not beside it: a picture never gets
                // to decide how big the card is. The picture is the whole
                // screen, so filling it scales it evenly and crops nothing.
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                Text(tab?.label ?? String(localized: "New tab"))
                    .font(.scaled(15))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .padding(.horizontal, 40)
            }
        }
        .clipped()
        .ignoresSafeArea(edges: edges)

    }
}

/// Behind the status bar: the page's own colour, so the page reads as
/// running up to the top edge. Where the clock wouldn't read on it (a white
/// page in dark mode, a black one in light), a soft fade of the app's ground
/// under the clock instead of a hard band.
struct Band: View {
    var tint: UIColor?
    var height: CGFloat

    var body: some View {
        // As in Safari: the colour of what's at the top of the page, carried
        // up behind the clock, so the page's bar reads as running to the
        // edge; the clock's text turns light or dark to read on it.
        (tint.map { Color(uiColor: $0) } ?? Color.clear)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .animation(.easeOut(duration: 0.2), value: tint)
            .allowsHitTesting(false)
    }
}

struct WebStage: UIViewRepresentable {
    let page: UIView?
    var foot: CGFloat = 0

    func makeUIView(context: Context) -> StageView { StageView() }

    func updateUIView(_ view: StageView, context: Context) {
        if view.foot != foot { view.foot = foot; view.setNeedsLayout() }
        view.show(page)
    }
}

final class StageView: UIView {
    private weak var current: UIView?
    var foot: CGFloat = 0
    private var pageFrame: CGRect {
        CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - foot))
    }

    /// In element fullscreen (Reddit's player, any site's own button) WebKit
    /// moves the web view into a window of its own. Taken back here by a
    /// layout pass (the rotation fullscreen allows starts one), its window
    /// went black: it stays where WebKit put it until fullscreen ends.
    private static func away(_ page: UIView?) -> Bool {
        guard let web = page as? WKWebView else { return false }
        return web.fullscreenState != .notInFullscreen
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if Self.away(current) { return }
        if let current, current.superview !== self, window != nil {
            addSubview(current)
        }
        current?.frame = pageFrame
    }

    func show(_ page: UIView?) {
        // Not "is it the same view" but "is it here": a web view can have only
        // one superview, and another stage asking for it takes it away.
        if let page, page.superview === self {
            current = page
            return
        }
        if page == nil, current == nil { return }
        if page != nil, page === current, Self.away(page) { return }

        current?.removeFromSuperview()
        current = page
        guard let page else { return }
        page.removeFromSuperview()
        page.frame = pageFrame
        addSubview(page)
        setNeedsLayout()
    }
}

/// The page as it was the instant it started to move, exactly as it was on
/// screen: its picture, and the band behind the clock over it, at the size
/// they had, so the two shrink and slide as one thing and nothing appears or
/// goes when the motion ends.
struct Still: View {
    let image: UIImage?
    var tint: UIColor?
    var top: CGFloat
    /// How much of the band still shows: none once the page has shrunk
    /// away from the clock, where it has nothing left to do.
    var band: CGFloat = 1

    var body: some View {
        ZStack(alignment: .top) {
            Palette.ground
            if let image {
                // The screen's own width, the picture's own proportions,
                // from the top: never filled into a frame of another shape,
                // which scaled it up and cropped it.
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            // The band the live page has behind the clock, part of the card:
            // it shrinks and slides with the page and is there when the live
            // page takes over again, so nothing pops in at the end.
            // The fade the live page has under the clock, only while the
            // card still sits where the page does.
            if band > 0.01 {
                Band(tint: tint, height: top)
                    .opacity(Double(band))
            }
        }
    }
}

/// A blur that grows toward the bottom edge, from nothing to its strongest at
/// the very edge, with no tint of its own: the page shows through, only
/// softer. UIKit has no public variable blur, so it is built from a few
/// plain blurs of rising strength, each held part-way through its animation
/// (the radius is what changes along the way; at these fractions the
/// material's tint stays out of it) and each masked to a band that overlaps
/// the next. With Reduce Transparency on, nothing: the page as it is.
struct Fade: UIViewRepresentable {
    /// The page's own darkness, when it's known: a dark page under a light
    /// iPhone fades into a dark blur, not a pale band (and the other way).
    var dark: Bool? = nil
    func makeUIView(context: Context) -> FadeView { FadeView() }
    func updateUIView(_ view: FadeView, context: Context) {
        let style: UIUserInterfaceStyle = dark.map { $0 ? .dark : .light } ?? .unspecified
        if view.overrideUserInterfaceStyle != style { view.overrideUserInterfaceStyle = style }
    }
}

/// The fade under the pill, following the page in front: its top colour
/// says whether it is a dark page (the bottom is rarely read on its own).
struct PageFade: View {
    @ObservedObject var tab: Tab
    var body: some View {
        Fade(dark: tab.edge.map { colour in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard colour.getRed(&r, green: &g, blue: &b, alpha: &a), a > 0.5 else { return nil }
            return 0.2126 * r + 0.7152 * g + 0.0722 * b < 0.4
        } ?? nil)
    }
}

final class FadeView: UIView {
    /// How far along each layer's blur is held, and where its band starts
    /// (0 the top of the fade, 1 the bottom edge).
    private static let steps: [(strength: CGFloat, from: CGFloat)] = [
        // Light: the page under the pill is still the page, readable and
        // tappable, only softened toward the edge.
        (0.03, 0.0), (0.06, 0.35), (0.11, 0.6), (0.18, 0.85),
    ]

    private var layers: [(view: UIVisualEffectView, mask: Gradient)] = []
    private var animators: [UIViewPropertyAnimator] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for step in Self.steps {
            let view = UIVisualEffectView(effect: nil)
            // A mask view, not a mask layer: a visual effect view drops its
            // blur under a layer mask.
            let mask = Gradient()
            let gradient = mask.layer as! CAGradientLayer
            gradient.startPoint = CGPoint(x: 0.5, y: 0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1)
            gradient.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
            // Each band fades in over the step above it, so no edge shows.
            let start = max(0, step.from - 0.25)
            gradient.locations = [NSNumber(value: Double(start)), NSNumber(value: Double(min(1, step.from + 0.15)))]
            view.mask = mask
            addSubview(view)
            layers.append((view, mask))
        }
        hold()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hold), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)
        // An animator held part-way loses its place when the app comes back.
        center.addObserver(self, selector: #selector(hold), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The blurs are held part-way with the look they were made in: made
    /// again when the look changes.
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.userInterfaceStyle != previous?.userInterfaceStyle { hold() }
    }

    @objc private func hold() {
        animators.forEach { $0.stopAnimation(true) }
        animators = []
        let solid = UIAccessibility.isReduceTransparencyEnabled
        for (index, layer) in layers.enumerated() {
            layer.view.effect = nil
            layer.view.isHidden = solid
            guard !solid else { continue }
            let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
                layer.view.effect = UIBlurEffect(style: .regular)
            }
            animator.pausesOnCompletion = true
            animator.fractionComplete = Self.steps[index].strength
            animators.append(animator)
        }
    }

    /// Held blurs set up before the view is in a window don't take: they are
    /// set up again once it is.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { hold() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers {
            layer.view.frame = bounds
            layer.mask.frame = layer.view.bounds
        }
        CATransaction.commit()
    }

    deinit {
        animators.forEach { $0.stopAnimation(true) }
    }

    final class Gradient: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
    }
}

/// Where a page couldn't be opened: what happened, and Try Again.
struct Failed: View {
    @ObservedObject var tab: Tab
    let failure: Tab.Failure

    var body: some View {
        ZStack {
            Palette.ground.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.scaled(26, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Text("Can't open this page")
                    .font(.scaled(19, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(failure.reason)
                    .font(.scaled(15))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                Text(Address.pretty(failure.url))
                    .font(.scaled(13))
                    .foregroundStyle(Palette.faint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button {
                    Feel.tick()
                    tab.failure = nil
                    tab.go(to: failure.url)
                } label: {
                    Text("Try Again")
                        .font(.scaled(15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 24)
                        .frame(height: 44)
                        .glass(Capsule(), interactive: true, else: Palette.wash)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            .padding(.horizontal, 40)
        }
    }
}

/// The page between full screen and its card: as wide as the screen and
/// cut from the top to the card's shape, then scaled and moved onto the
/// card, its corners rounding as it goes. At 0 it is the page; at 1 it is
/// the card's picture, to the point.
struct Zoom: View, Animatable {
    let image: UIImage?
    var tint: UIColor?
    var top: CGFloat
    /// Animated as one number, so every part of it (size, crop, corners,
    /// place) moves together on the same curve, never apart.
    var progress: CGFloat
    var walk: CGFloat = 0
    var dragY: CGFloat = 0
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(progress, AnimatablePair(walk, dragY)) }
        set { progress = newValue.first; walk = newValue.second.first; dragY = newValue.second.second }
    }
    let screen: CGSize
    /// Where the page starts across: past the Duo's rail when it is on the
    /// left.
    var x0: CGFloat = 0
    let target: CGRect
    /// Whose page it is: its name comes down under it, to where it sits
    /// under the card.
    var tab: Tab?
    /// Large cards wear their name over them, left-aligned.
    var nameAbove = false

    var body: some View {
        let p = max(0, progress)
        let clamped = min(1, p)
        let end = target.width / max(1, screen.width)
        let scale = 1 + (end - 1) * p
        // The card's height, at the screen's width.
        let cut = target.height / max(0.01, end)
        let height = screen.height + (cut - screen.height) * p
        let radius = ((nameAbove ? 22 : 18) * clamped) / max(0.01, scale)
        ZStack(alignment: .top) {
            Palette.ground
            if let image, image.size.width > 0 {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: screen.width, height: screen.width * image.size.height / image.size.width)
            }
            if p < 0.25 {
                Band(tint: tint, height: top).opacity(Double(1 - p * 4))
            }
        }
        .frame(width: screen.width, height: height, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.14 * Double(p)), radius: 12 / max(0.01, scale), y: 4 / max(0.01, scale))
        .scaleEffect(scale, anchor: .topLeading)
        .offset(x: x0 + (target.minX - x0) * p + walk * (1 - clamped), y: target.minY * p + dragY * (1 - clamped))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            if let tab {
                // At the card's own width from the start, so its words are
                // cut once and never again: re-cut on every frame as the
                // width changed, they jumped sideways while going down.
                if nameAbove {
                    CardName(tab: tab, live: true)
                        .frame(width: target.width, height: 30, alignment: .leading)
                        .offset(x: x0 + (target.minX - x0) * p + walk * (1 - clamped), y: target.minY * p + dragY * (1 - clamped) - 30)
                        .opacity(Double(max(0, min(1, (p - 0.15) / 0.6))))
                } else {
                CardName(tab: tab, live: true)
                    .frame(width: target.width)
                    .offset(x: x0 + (target.minX - x0) * p + walk * (1 - clamped) + (screen.width * scale - target.width) / 2,
                            y: target.minY * p + dragY * (1 - clamped) + height * scale + 7)
                    .opacity(Double(max(0, min(1, (p - 0.15) / 0.6))))
                }
            }
        }
        // Only `progress` moves: left to animate on their own, the size,
        // scale and place slid from the last card's to the new one's.
        .transaction { $0.animation = nil }
    }
}

// MARK: - UIKit Safari Stage

enum StageLayout: Equatable {
    case deck, grid, list
}

@MainActor
final class SafariStageController {
    weak var view: SafariStageView?

    func grab(_ moved: CGSize) {
        view?.grab(moved)
    }

    func grabbed(_ moved: CGSize, speed: CGSize) {
        view?.grabbed(moved, speed: speed)
    }
}

struct SafariStage: UIViewRepresentable {
    let tabs: [Tab]
    let activeID: Tab.ID?
    let showingTabs: Bool
    let locked: Bool
    let layout: StageLayout
    let topInset: CGFloat
    let bottomInset: CGFloat
    let topRoom: CGFloat
    let footRoom: CGFloat
    let padL: CGFloat
    let padR: CGFloat
    let controller: SafariStageController

    var onActiveChange: (Bool) -> Void
    var onHeadingChange: (String?) -> Void
    var onShowingTabsChange: (Bool, CGFloat) -> Void
    var onSelectTab: (Tab) -> Void
    var onNewTab: () -> Void
    var onCloseTab: (Tab) -> Void

    func makeUIView(context: Context) -> SafariStageView {
        let view = SafariStageView()
        controller.view = view
        return view
    }

    func updateUIView(_ view: SafariStageView, context: Context) {
        controller.view = view
        view.onActiveChange = onActiveChange
        view.onHeadingChange = onHeadingChange
        view.onShowingTabsChange = onShowingTabsChange
        view.onSelectTab = onSelectTab
        view.onNewTab = onNewTab
        view.onCloseTab = onCloseTab
        view.sync(
            tabs: tabs,
            activeID: activeID,
            showingTabs: showingTabs,
            locked: locked,
            layout: layout,
            topInset: topInset,
            bottomInset: bottomInset,
            topRoom: topRoom,
            footRoom: footRoom,
            padL: padL,
            padR: padR
        )
    }
}

@MainActor
final class SafariStageView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private enum Mode { case idle, dragging, switcher, animating }

    var onActiveChange: ((Bool) -> Void)?
    var onHeadingChange: ((String?) -> Void)?
    var onShowingTabsChange: ((Bool, CGFloat) -> Void)?
    var onSelectTab: ((Tab) -> Void)?
    var onNewTab: (() -> Void)?
    var onCloseTab: ((Tab) -> Void)?

    private var tabs: [Tab] = []
    private var activeID: Tab.ID?
    private var showingTabs = false
    private var locked = false
    private var layout: StageLayout = .deck
    private var topInset: CGFloat = 0
    private var bottomInset: CGFloat = 0
    private var topRoom: CGFloat = 56
    private var footRoom: CGFloat = 66
    private var padL: CGFloat = 14
    private var padR: CGFloat = 14

    private var mode: Mode = .idle
    private var lastPeekedSide: Int = 0
    private var visiblyPeekingSide: Int = 0
    private var currentHeading: String?

    private let scrollView = UIScrollView()
    private var cardViews: [Tab.ID: SafariCardView] = [:]
    private let ghostNewTabCard = SafariCardView()

    private var activeAnimator: UIViewPropertyAnimator?
    private var transitionToken: Int = 0
    private var lastLayoutSize: CGSize = .zero
    private var neighborLink: CADisplayLink?
    private var settleLink: CADisplayLink?
    private var switcherLink: CADisplayLink?
    private var switcherSettleStart: CFTimeInterval = 0
    private var switcherSettleStartOffset: CGFloat = 0
    private var switcherSettleFrom: [Tab.ID: (rect: CGRect, alpha: CGFloat)] = [:]
    private var neighborSlideOffset: CGFloat = 0
    private var neighborSlideAlpha: CGFloat = 0
    private var lastNeighborCardRect: CGRect = .zero
    private var lastNeighborCorner: CGFloat = 40
    private var pullDownPan: UIPanGestureRecognizer!
    private var pullStartIndex: Int = 0
    private var pullStartRect: CGRect = .zero
    private var dragBias: CGSize = .zero
    private var lastScrollTickIndex: Int?
    private var scrollDragStartIndex: Int = 0

    private let cardGap: CGFloat = 16

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isHidden = true

        scrollView.clipsToBounds = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.decelerationRate = .fast
        scrollView.delegate = self
        scrollView.isScrollEnabled = false
        addSubview(scrollView)

        ghostNewTabCard.isHidden = true
        addSubview(ghostNewTabCard)

        pullDownPan = UIPanGestureRecognizer(target: self, action: #selector(handlePullDown(_:)))
        pullDownPan.delegate = self
        addGestureRecognizer(pullDownPan)
        scrollView.panGestureRecognizer.require(toFail: pullDownPan)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        neighborLink?.invalidate()
        settleLink?.invalidate()
        switcherLink?.invalidate()
        activeAnimator?.stopAnimation(true)
    }

    private func stopActiveTransition() {
        switcherLink?.invalidate()
        switcherLink = nil
        activeAnimator?.stopAnimation(true)
        activeAnimator = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            if mode == .switcher && pullStartRect == .zero {
                layoutSwitcher(animated: false)
            }
        }
    }

    // MARK: - Metrics

    private var screenW: CGFloat { max(1, bounds.width) }
    private var screenH: CGFloat { max(1, bounds.height) }

    private var cardShape: CGFloat {
        screenW > 1 ? max(0.5, min(2.4, screenH / screenW)) : 2.1
    }

    private var switcherCardW: CGFloat {
        let across = (screenW - padL - padR) * 0.62
        let tall = screenH - topRoom - footRoom - 30 - 48
        return max(80, min(across, tall / cardShape)).rounded()
    }

    private var switcherCardH: CGFloat {
        (switcherCardW * cardShape).rounded()
    }

    private var switcherRestTop: CGFloat {
        let free = screenH - topRoom - footRoom - 30 - switcherCardH
        return topRoom + 30 + max(0, free / 2)
    }

    private var switcherLeftMargin: CGFloat {
        padL + (screenW - padL - padR - switcherCardW) / 2
    }

    private var switcherStep: CGFloat {
        switcherCardW + cardGap
    }

    private var activeIndex: Int {
        tabs.firstIndex { $0.id == activeID } ?? max(0, tabs.count - 1)
    }

    private var gridWidth: CGFloat {
        max(80, screenW - padL - padR)
    }

    private var gridCols: Int {
        max(2, Int((gridWidth + 12) / (170 + 12)))
    }

    private var gridCardW: CGFloat {
        let cols = CGFloat(gridCols)
        return max(80, (gridWidth - 12 * (cols - 1)) / cols).rounded()
    }

    private var gridPictureH: CGFloat {
        let shape = screenW > 1 ? max(0.75, min(1.3, screenH / screenW)) : 1.3
        return (gridCardW * shape).rounded()
    }

    private var gridCardH: CGFloat {
        gridPictureH + 26
    }

    private func gridSlot(index: Int) -> CGRect {
        let cols = max(1, gridCols)
        let col = index % cols
        let row = index / cols
        let x = padL + CGFloat(col) * (gridCardW + 12)
        let y = CGFloat(row) * (gridCardH + 12)
        return CGRect(x: x, y: y, width: gridCardW, height: gridPictureH)
    }

    // MARK: - Sync from SwiftUI

    func sync(
        tabs: [Tab],
        activeID: Tab.ID?,
        showingTabs: Bool,
        locked: Bool,
        layout: StageLayout,
        topInset: CGFloat,
        bottomInset: CGFloat,
        topRoom: CGFloat,
        footRoom: CGFloat,
        padL: CGFloat,
        padR: CGFloat
    ) {
        let orderChanged = self.tabs.map(\.id) != tabs.map(\.id)
        let activeChanged = self.activeID != activeID
        let tabsStateChanged = self.showingTabs != showingTabs
        let layoutChanged = self.layout != layout

        self.tabs = tabs
        self.activeID = activeID
        self.showingTabs = showingTabs
        self.locked = locked
        self.layout = layout
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.topRoom = topRoom
        self.footRoom = footRoom
        self.padL = padL
        self.padR = padR

        let validIDs = Set(tabs.map(\.id))
        for (id, card) in cardViews where !validIDs.contains(id) {
            if !card.isClosing && mode != .animating {
                card.removeFromSuperview()
            }
            cardViews.removeValue(forKey: id)
        }
        let cardStyle: StageLayout = (layout == .grid) ? .grid : .deck
        for tab in tabs {
            let card: SafariCardView
            if let existing = cardViews[tab.id] {
                card = existing
            } else {
                card = SafariCardView()
                card.onTap = { [weak self] in self?.pickCard(tab) }
                card.onClose = { [weak self] in self?.closeCard(tab) }
                cardViews[tab.id] = card
            }
            card.style = cardStyle
            card.configure(
                tab: tab,
                live: tab.id == activeID,
                hidden: locked && tab.isPrivate
            )
        }

        if (mode == .switcher || mode == .animating) && showingTabs {
            if layoutChanged {
                let targetLayout = layout
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.layout == targetLayout, self.showingTabs else { return }
                    self.stopActiveTransition()
                    self.mode = .switcher
                    if targetLayout == .list {
                        self.scrollView.isScrollEnabled = false
                        self.isHidden = true
                        self.onActiveChange?(false)
                    } else {
                        self.scrollView.isScrollEnabled = true
                        self.prepareCardsForTransition()
                        self.isHidden = false
                        self.alpha = 1
                        self.configureScrollViewForLayout(centerIndex: self.activeIndex)
                        for tab in self.tabs {
                            guard let card = self.cardViews[tab.id] else { continue }
                            card.transform = .identity
                            if card.superview !== self.scrollView {
                                let inScroll = self.convert(card.frame, to: self.scrollView)
                                self.scrollView.addSubview(card)
                                card.frame = inScroll
                                card.layoutIfNeeded()
                            }
                        }
                        self.layoutSwitcher(animated: true)
                        self.onActiveChange?(true)
                    }
                }
            } else if orderChanged {
                DispatchQueue.main.async { [weak self] in
                    guard let self, (self.mode == .switcher || self.mode == .animating), self.showingTabs else { return }
                    self.layoutSwitcher(animated: true)
                }
            } else if mode == .switcher && activeChanged {
                for tab in tabs {
                    cardViews[tab.id]?.updateLive(tab.id == activeID)
                }
            }
        }

        if tabsStateChanged {
            let targetOpen = showingTabs
            DispatchQueue.main.async { [weak self] in
                guard let self, self.showingTabs == targetOpen else { return }
                if !targetOpen {
                    self.setShowingTabs(false)
                } else if self.mode != .dragging {
                    self.setShowingTabs(true)
                }
            }
        }
    }

    // MARK: - External showingTabs toggle

    func setShowingTabs(_ open: Bool) {
        if open {
            guard mode != .dragging else { return }
            let wasAnimating = (mode == .animating)
            transitionToken += 1
            settleLink?.invalidate()
            settleLink = nil
            switcherSettleStart = 0
            switcherSettleFrom.removeAll()
            if wasAnimating {
                for tab in tabs {
                    guard let card = cardViews[tab.id] else { continue }
                    let rawFrame = card.layer.presentation()?.frame ?? card.frame
                    let inSelf = card.superview === scrollView ? convert(rawFrame, from: scrollView) : rawFrame
                    if card.superview !== self { addSubview(card) }
                    card.frame = inSelf
                    card.layoutIfNeeded()
                }
                stopActiveTransition()
            }
            prepareCardsForTransition()
            isHidden = false
            alpha = 1
            layer.removeAllAnimations()
            onActiveChange?(true)
            if !wasAnimating {
                placeAllCardsAtFullScreenStart(centerIndex: activeIndex)
            }
            animateToSwitcher(initialVelocity: .zero, notifySwiftUI: false)
        } else if mode != .idle {
            if layout == .list {
                transitionToken += 1
                stopActiveTransition()
                for card in cardViews.values { card.isHidden = true }
                ghostNewTabCard.isHidden = true
                mode = .idle
                isHidden = true
                alpha = 1
                DispatchQueue.main.async { [weak self] in self?.onActiveChange?(false) }
                return
            }
            animateToFullScreen(targetIndex: activeIndex, isNewTab: false, initialVelocity: .zero, notifySwiftUI: false)
        }
    }

    // MARK: - Pill 2D Freeform Drag

    func grab(_ moved: CGSize) {
        if mode == .switcher || (mode == .animating && showingTabs) {
            // Dragging down on the pill while the switcher is open or opening pulls it straight back down.
            if moved.height > 0 || pullStartRect != .zero {
                if layout == .list && isHidden {
                    prepareCardsForTransition()
                    isHidden = false
                    alpha = 1
                    layer.removeAllAnimations()
                    onActiveChange?(true)
                }
                if mode == .animating {
                    freezePresentationFrames()
                    stopActiveTransition()
                    mode = .switcher
                }
                if pullStartRect == .zero {
                    beginPullDown(fromPill: true)
                }
                updatePullDown(dy: max(0, moved.height))
            }
            return
        }
        let grabAnchorY = max(100, screenH - bottomInset - 32)
        if mode == .animating {
            transitionToken += 1
            freezePresentationFrames()
            stopActiveTransition()
            if tabs.indices.contains(activeIndex), let card = cardViews[tabs[activeIndex].id] {
                let currentScale = max(0.44, min(1.0, card.frame.width / max(1, screenW)))
                let currentUp = (1.0 - currentScale) * grabAnchorY
                dragBias = CGSize(width: card.frame.midX - screenW * 0.5, height: -currentUp)
            } else {
                dragBias = .zero
            }
            mode = .dragging
            isHidden = false
            alpha = 1
            layer.removeAllAnimations()
            onActiveChange?(true)
        }
        if mode == .idle {
            transitionToken += 1
            mode = .dragging
            lastPeekedSide = 0
            visiblyPeekingSide = 0
            neighborSlideOffset = 0
            neighborSlideAlpha = 0
            dragBias = .zero
            prepareCardsForTransition()
            isHidden = false
            alpha = 1
            layer.removeAllAnimations()
            onActiveChange?(true)
        }
        guard mode == .dragging, !tabs.isEmpty else { return }

        let dx = moved.width + dragBias.width
        let rawDy = moved.height + dragBias.height
        let dy = rawDy <= 0 ? rawDy : rawDy * 0.22
        let up = max(0, -dy)
        let anchorRatio = grabAnchorY / max(1, screenH)
        let thumbY = grabAnchorY + dy
        let topLimit = min(topInset + 24, up * 0.45)

        let rawScale = min(1.0, (thumbY - topLimit) / grabAnchorY)
        let knee: CGFloat = 0.56
        let minScale: CGFloat = 0.44
        let verticalScale: CGFloat
        if rawScale >= knee {
            verticalScale = rawScale
        } else {
            let over = knee - rawScale
            let maxDrop = knee - minScale
            verticalScale = knee - maxDrop * (1 - exp(-over / maxDrop))
        }
        let sideScale = 1.0 - 0.05 * min(1, abs(dx) / max(1, screenW * 0.45))
        let scale = min(verticalScale, sideScale)

        let cardW = screenW * scale
        let cardH = screenH * scale
        let liftProgress = min(1, up / 80)
        let corner: CGFloat = 40 + (22 - 40) * liftProgress

        let cardTop: CGFloat
        if up > 0 {
            let rawTop = thumbY - anchorRatio * cardH
            cardTop = rawTop >= topLimit ? rawTop : topLimit - 6 * (1 - exp(-(topLimit - rawTop) / 40))
        } else {
            cardTop = (screenH - cardH) * 0.5 + dy * 0.35
        }

        let activeIdx = activeIndex
        let activeTab = tabs[activeIdx]
        let hasPrev = activeIdx > 0
        let hasNext = activeIdx + 1 < tabs.count
        let effectiveDx: CGFloat = (dx > 0 && !hasPrev) ? dx * 0.25 : dx
        let activeX = (screenW - cardW) * 0.5 + effectiveDx

        let nameOpacity = max(0, min(1, (up - 16) / 48))
        let shadowStrength = 0.10 + 0.08 * liftProgress

        let peekThreshold = 4 + (screenW * 0.14 - 4) * min(1, up / 40)
        let sidewaysDominant = up < 16 || abs(effectiveDx) > up * 0.55
        let peekSide: Int
        if sidewaysDominant && effectiveDx > peekThreshold && hasPrev {
            peekSide = -1
        } else if sidewaysDominant && effectiveDx < -peekThreshold {
            peekSide = 1
        } else {
            peekSide = 0
        }

        if peekSide != lastPeekedSide {
            if peekSide != 0 {
                Feel.cross()
                if visiblyPeekingSide != peekSide {
                    neighborSlideAlpha = 0
                    neighborSlideOffset = CGFloat(peekSide) * 56
                }
                visiblyPeekingSide = peekSide
                animateNeighbor(toAlpha: 1, toOffset: 0, side: peekSide)
            } else if visiblyPeekingSide != 0 {
                animateNeighbor(toAlpha: 0, toOffset: CGFloat(visiblyPeekingSide) * 56, side: visiblyPeekingSide)
            }
            lastPeekedSide = peekSide
        }

        let nextHeading: String?
        if up < 24 && abs(effectiveDx) > screenW * 0.14 {
            if effectiveDx > 0, hasPrev {
                nextHeading = tabs[activeIdx - 1].short
            } else if effectiveDx < 0 {
                nextHeading = hasNext ? tabs[activeIdx + 1].short : String(localized: "New tab")
            } else {
                nextHeading = nil
            }
        } else {
            nextHeading = nil
        }
        if nextHeading != currentHeading {
            currentHeading = nextHeading
            onHeadingChange?(nextHeading)
        }

        if let activeCard = cardViews[activeTab.id] {
            if activeCard.superview !== self { addSubview(activeCard) }
            activeCard.isHidden = false
            activeCard.alpha = 1
            activeCard.applyFrame(
                CGRect(x: activeX, y: cardTop, width: cardW, height: cardH),
                cornerRadius: corner,
                nameAlpha: nameOpacity,
                shadowAlpha: shadowStrength
            )
            bringSubviewToFront(activeCard)
        }

        let drawSide = peekSide != 0 ? peekSide : visiblyPeekingSide
        let nOffset = neighborSlideOffset
        let nAlpha = neighborSlideAlpha
        if drawSide == -1 {
            lastNeighborCardRect = CGRect(x: activeX - cardW - cardGap, y: cardTop, width: cardW, height: cardH)
        } else if drawSide == 1 {
            lastNeighborCardRect = CGRect(x: activeX + cardW + cardGap, y: cardTop, width: cardW, height: cardH)
        }
        lastNeighborCorner = corner

        for (idx, tab) in tabs.enumerated() where idx != activeIdx {
            guard let card = cardViews[tab.id] else { continue }
            if drawSide == -1 && idx == activeIdx - 1 {
                if card.superview !== self { addSubview(card) }
                card.isHidden = false
                card.alpha = nAlpha
                card.applyFrame(
                    lastNeighborCardRect.offsetBy(dx: nOffset, dy: 0),
                    cornerRadius: corner,
                    nameAlpha: nameOpacity * nAlpha,
                    shadowAlpha: shadowStrength
                )
            } else if drawSide == 1 && idx == activeIdx + 1 {
                if card.superview !== self { addSubview(card) }
                card.isHidden = false
                card.alpha = nAlpha
                card.applyFrame(
                    lastNeighborCardRect.offsetBy(dx: nOffset, dy: 0),
                    cornerRadius: corner,
                    nameAlpha: nameOpacity * nAlpha,
                    shadowAlpha: shadowStrength
                )
            } else {
                card.isHidden = true
            }
        }

        if drawSide == 1 && !hasNext {
            ghostNewTabCard.isHidden = false
            ghostNewTabCard.alpha = nAlpha
            ghostNewTabCard.configureNewTabGhost()
            ghostNewTabCard.applyFrame(
                lastNeighborCardRect.offsetBy(dx: nOffset, dy: 0),
                cornerRadius: corner,
                nameAlpha: nameOpacity * nAlpha,
                shadowAlpha: shadowStrength
            )
        } else {
            ghostNewTabCard.isHidden = true
        }
    }

    func grabbed(_ moved: CGSize, speed: CGSize) {
        if mode == .switcher && pullStartRect != .zero {
            endPullDown(dy: max(0, moved.height), vy: speed.height)
            return
        }
        guard mode == .dragging, !tabs.isEmpty else { return }
        neighborLink?.invalidate()
        neighborLink = nil
        neighborSlideOffset = 0
        neighborSlideAlpha = 0
        if currentHeading != nil {
            currentHeading = nil
            onHeadingChange?(nil)
        }

        let dx = moved.width + dragBias.width
        let rawDy = moved.height + dragBias.height
        let dy = rawDy <= 0 ? rawDy : rawDy * 0.22
        let up = max(0, -dy)
        dragBias = .zero
        let vx = speed.width
        let vy = speed.height

        let activeIdx = activeIndex
        let hasPrev = activeIdx > 0
        let hasNext = activeIdx + 1 < tabs.count

        let projectedDx = dx + Self.projectFast(vx)
        let projectedUp = up + Self.projectFast(-vy)
        let peeking = lastPeekedSide
        let activeFlickUp = -vy > 280 && -vy > abs(vx) * 1.2
        let flickedBackCenter = (peeking == -1 && projectedDx < screenW * 0.06) || (peeking == 1 && projectedDx > -screenW * 0.06)
        let honorPeek = peeking != 0 && !activeFlickUp && !flickedBackCenter
        let quickSideFlick = up < 48 && (abs(projectedDx) > screenW * 0.14 || abs(dx) > screenW * 0.12) && abs(projectedDx) >= projectedUp * 1.15
        let swappedSideways = honorPeek || quickSideFlick

        let releaseVelocity = CGPoint(x: vx, y: vy)

        if swappedSideways {
            let goPrev = honorPeek ? (peeking == -1) : (dx > 0)
            if goPrev && hasPrev {
                animateToFullScreen(targetIndex: activeIdx - 1, isNewTab: false, initialVelocity: releaseVelocity, notifySwiftUI: false)
                return
            } else if !goPrev {
                animateToFullScreen(targetIndex: hasNext ? activeIdx + 1 : activeIdx, isNewTab: !hasNext, initialVelocity: releaseVelocity, notifySwiftUI: false)
                return
            }
        }

        if projectedUp > 36 || (-vy > 320 && up > 10) {
            animateToSwitcher(initialVelocity: releaseVelocity, notifySwiftUI: true)
            return
        }

        animateToFullScreen(targetIndex: activeIdx, isNewTab: false, initialVelocity: releaseVelocity, notifySwiftUI: false)
    }

    /// Apple WWDC 2018 Designing Fluid Interfaces fast projection (rate = 0.99).
    private static func projectFast(_ velocity: CGFloat) -> CGFloat {
        let rate: CGFloat = 0.99
        return (velocity / 1000) * rate / (1 - rate)
    }

    /// Normalizes screen-space velocity into UIKit UISpringTimingParameters units (fraction of remaining distance per second),
    /// capping opposing velocity so fast overshoots round off smoothly instead of snapping back.
    private static func springVelocity(_ screenVelocity: CGFloat, from start: CGFloat, to target: CGFloat, minMag: CGFloat = -0.3, maxMag: CGFloat = 3.5) -> CGFloat {
        let delta = target - start
        guard abs(delta) > 4 else { return 0 }
        let normalized = screenVelocity / delta
        return max(minMag, min(maxMag, normalized))
    }

    private static func makeSpringAnimator(stiffness: CGFloat, damping: CGFloat, initialVelocity: CGVector) -> UIViewPropertyAnimator {
        if UIAccessibility.isReduceMotionEnabled {
            return UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
        }
        let timing = UISpringTimingParameters(mass: 1, stiffness: stiffness, damping: damping, initialVelocity: initialVelocity)
        return UIViewPropertyAnimator(duration: 0, timingParameters: timing)
    }

    // MARK: - Animators

    private func animateNeighbor(toAlpha targetAlpha: CGFloat, toOffset targetOffset: CGFloat, side: Int) {
        neighborLink?.invalidate()
        let startOffset = neighborSlideAlpha < 0.05 ? CGFloat(side) * 56 : neighborSlideOffset
        let startAlpha = neighborSlideAlpha
        let startTime = CACurrentMediaTime()
        let duration: CFTimeInterval = 0.18
        let link = CADisplayLink(target: DisplayProxy { [weak self] link in
            guard let self, self.mode == .dragging else {
                link.invalidate()
                return
            }
            let elapsed = CACurrentMediaTime() - startTime
            let t = min(1, elapsed / duration)
            let eased = 1 - pow(1 - t, 3)
            self.neighborSlideOffset = startOffset + (targetOffset - startOffset) * eased
            self.neighborSlideAlpha = startAlpha + (targetAlpha - startAlpha) * eased
            self.applyCurrentNeighborTransform()
            if t >= 1 {
                link.invalidate()
                self.neighborLink = nil
                if targetAlpha == 0 {
                    self.visiblyPeekingSide = 0
                    self.applyCurrentNeighborTransform()
                }
            }
        }, selector: #selector(DisplayProxy.step(_:)))
        link.add(to: .main, forMode: .common)
        neighborLink = link
    }

    private func applyCurrentNeighborTransform() {
        let activeIdx = activeIndex
        let side = visiblyPeekingSide
        let targetIdx = activeIdx + side
        let hasNext = activeIdx + 1 < tabs.count
        if side == 0 {
            for (idx, tab) in tabs.enumerated() where idx != activeIdx {
                cardViews[tab.id]?.isHidden = true
            }
            ghostNewTabCard.isHidden = true
            return
        }
        let rect = lastNeighborCardRect.offsetBy(dx: neighborSlideOffset, dy: 0)
        if side == 1 && !hasNext {
            ghostNewTabCard.isHidden = false
            ghostNewTabCard.alpha = neighborSlideAlpha
            ghostNewTabCard.applyFrame(
                rect,
                cornerRadius: lastNeighborCorner,
                nameAlpha: neighborSlideAlpha,
                shadowAlpha: 0.18
            )
        } else if tabs.indices.contains(targetIdx), let card = cardViews[tabs[targetIdx].id] {
            card.isHidden = false
            card.alpha = neighborSlideAlpha
            card.applyFrame(
                rect,
                cornerRadius: lastNeighborCorner,
                nameAlpha: neighborSlideAlpha,
                shadowAlpha: 0.18
            )
        }
    }

    private func prepareCardsForTransition() {
        for tab in tabs {
            if tab.id == activeID, !tab.isBlank {
                _ = tab.now()
            }
            if let card = cardViews[tab.id], !card.isClosing {
                card.transform = .identity
                card.configure(
                    tab: tab,
                    live: tab.id == activeID,
                    hidden: locked && tab.isPrivate
                )
            }
        }
    }

    private func placeAllCardsAtFullScreenStart(centerIndex: Int) {
        for (idx, tab) in tabs.enumerated() {
            guard let card = cardViews[tab.id] else { continue }
            if card.superview !== self { addSubview(card) }
            card.isHidden = false
            card.alpha = idx == centerIndex ? 1 : 0
            let offset = CGFloat(idx - centerIndex) * (screenW + cardGap)
            card.applyFrame(
                CGRect(x: offset, y: 0, width: screenW, height: screenH),
                cornerRadius: 40,
                nameAlpha: 0,
                shadowAlpha: 0
            )
        }
    }

    private func configureScrollViewForLayout(centerIndex: Int) {
        if layout == .grid {
            scrollView.alwaysBounceHorizontal = false
            scrollView.alwaysBounceVertical = true
            scrollView.decelerationRate = .normal
            let topPad = topInset + topRoom + 4
            let bottomPad = bottomInset + footRoom + 8
            let cols = max(1, gridCols)
            let rows = (tabs.count + cols - 1) / cols
            let totalH = CGFloat(rows) * gridCardH + CGFloat(max(0, rows - 1)) * 12 + 8
            scrollView.contentInset = UIEdgeInsets(top: topPad, left: 0, bottom: bottomPad, right: 0)
            scrollView.contentSize = CGSize(width: screenW, height: max(0, totalH))
            let visibleH = max(1, screenH - topPad - bottomPad)
            let maxOffsetY = max(-topPad, totalH - visibleH - topPad)
            let rowTop = CGFloat(centerIndex / cols) * (gridCardH + 12)
            let idealY = rowTop + gridCardH * 0.5 - visibleH * 0.5 - topPad
            let targetY = totalH <= visibleH ? -topPad : max(-topPad, min(maxOffsetY, idealY))
            scrollView.contentOffset = CGPoint(x: 0, y: targetY)
        } else {
            scrollView.alwaysBounceHorizontal = true
            scrollView.alwaysBounceVertical = false
            scrollView.decelerationRate = .fast
            scrollView.contentInset = .zero
            let contentW = switcherLeftMargin * 2 + CGFloat(max(0, tabs.count - 1)) * switcherStep + switcherCardW
            scrollView.contentSize = CGSize(width: max(screenW, contentW), height: screenH)
            scrollView.contentOffset = CGPoint(x: CGFloat(centerIndex) * switcherStep, y: 0)
            lastScrollTickIndex = centerIndex
        }
    }

    private func listFlickRect(from activeFrame: CGRect, velocity: CGPoint) -> CGRect {
        let endW = (activeFrame.width * 0.20).rounded()
        let endH = (activeFrame.height * 0.20).rounded()
        let targetCenterX = activeFrame.midX + (screenW * 0.5 - activeFrame.midX) * 0.55 + max(-70, min(70, velocity.x * 0.10))
        let targetCenterY = screenH * 0.46 - min(100, max(20, -velocity.y * 0.08))
        return CGRect(x: targetCenterX - endW * 0.5, y: targetCenterY - endH * 0.5, width: endW, height: endH)
    }

    private func animateToSwitcher(initialVelocity: CGPoint, notifySwiftUI: Bool) {
        transitionToken += 1
        let token = transitionToken
        settleLink?.invalidate()
        settleLink = nil
        switcherSettleStart = 0
        switcherSettleFrom.removeAll()
        stopActiveTransition()
        mode = .animating
        ghostNewTabCard.isHidden = true

        if notifySwiftUI {
            showingTabs = true
            onShowingTabsChange?(true, initialVelocity.y)
        }

        let centerIdx = activeIndex
        let centerFloat = CGFloat(centerIdx)

        if layout == .list {
            scrollView.isScrollEnabled = false
            let fallbackRect = CGRect(x: (screenW - screenW * 0.8) * 0.5, y: topInset + 24, width: screenW * 0.8, height: screenH * 0.8)
            let activeFrame = tabs.indices.contains(centerIdx) ? (cardViews[tabs[centerIdx].id]?.frame ?? fallbackRect) : fallbackRect
            let endRect = listFlickRect(from: activeFrame, velocity: initialVelocity)
            let vNorm = CGVector(
                dx: Self.springVelocity(initialVelocity.x, from: activeFrame.midX, to: endRect.midX, maxMag: 4.5),
                dy: Self.springVelocity(initialVelocity.y, from: activeFrame.midY, to: endRect.midY, maxMag: 4.5)
            )
            let animator = Self.makeSpringAnimator(stiffness: 220, damping: 28, initialVelocity: vNorm)
            animator.addAnimations {
                for (idx, tab) in self.tabs.enumerated() {
                    guard let card = self.cardViews[tab.id] else { continue }
                    if idx == centerIdx {
                        card.applyFrame(endRect, cornerRadius: 28, nameAlpha: 0, shadowAlpha: 0, animated: true)
                    }
                    card.alpha = 0
                }
            }
            animator.addCompletion { [weak self] position in
                guard let self, position == .end, self.transitionToken == token, self.activeAnimator === animator, self.showingTabs else { return }
                self.activeAnimator = nil
                self.mode = .switcher
                self.isHidden = true
                self.alpha = 1
                DispatchQueue.main.async { [weak self] in self?.onActiveChange?(false) }
                Feel.land()
            }
            activeAnimator = animator
            animator.startAnimation()
            return
        }

        scrollView.isScrollEnabled = true
        configureScrollViewForLayout(centerIndex: centerIdx)
        let viewportLeft = scrollView.contentOffset.x + switcherLeftMargin
        let targetCorner: CGFloat = (layout == .grid) ? 18 : 22
        let centerGridRect = gridSlot(index: centerIdx)

        for (idx, tab) in tabs.enumerated() {
            guard let card = cardViews[tab.id] else { continue }
            card.layer.zPosition = (layout == .grid) ? (idx == centerIdx ? 10 : 0) : CGFloat(idx)
            card.interactive = true
            card.transform = .identity
            if card.superview === self && !card.isHidden && card.alpha > 0.05 && (layout != .grid || idx == centerIdx) {
                let inScroll = scrollView.convert(card.frame, from: self)
                scrollView.addSubview(card)
                card.frame = inScroll
            } else {
                scrollView.addSubview(card)
                if layout == .grid {
                    let rect = gridSlot(index: idx)
                    card.applyFrame(
                        rect.insetBy(dx: 12, dy: 12),
                        cornerRadius: 18,
                        nameAlpha: 0,
                        shadowAlpha: 0
                    )
                    card.alpha = 0
                    card.isHidden = false
                } else {
                    let slot = switcherSlot(index: idx, centerFloat: centerFloat, viewportLeft: viewportLeft)
                    let entryDx: CGFloat = idx < centerIdx ? -screenW * 0.35 : (idx > centerIdx ? screenW * 0.55 : 0)
                    card.applyFrame(
                        slot.rect.offsetBy(dx: entryDx, dy: 0),
                        cornerRadius: 22,
                        nameAlpha: 0,
                        shadowAlpha: 0
                    )
                    card.alpha = 0
                    card.isHidden = slot.hidden
                }
            }
        }

        let targetRect = (layout == .grid) ? centerGridRect : switcherSlot(index: centerIdx, centerFloat: centerFloat, viewportLeft: viewportLeft).rect
        let activeFrame = tabs.indices.contains(centerIdx) ? (cardViews[tabs[centerIdx].id]?.frame ?? targetRect) : targetRect

        if UIAccessibility.isReduceMotionEnabled {
            let animator = UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
            animator.addAnimations {
                if self.layout == .grid {
                    for (idx, tab) in self.tabs.enumerated() {
                        guard let card = self.cardViews[tab.id] else { continue }
                        let rect = self.gridSlot(index: idx)
                        card.isHidden = false
                        card.alpha = 1
                        card.applyFrame(rect, cornerRadius: targetCorner, nameAlpha: 1, shadowAlpha: tab.id == self.activeID ? 0.16 : 0.07, animated: true)
                    }
                } else {
                    for (idx, tab) in self.tabs.enumerated() {
                        guard let card = self.cardViews[tab.id] else { continue }
                        let slot = self.switcherSlot(index: idx, centerFloat: centerFloat, viewportLeft: viewportLeft)
                        card.isHidden = slot.hidden
                        card.alpha = slot.cardAlpha
                        card.applyFrame(slot.rect, cornerRadius: targetCorner, nameAlpha: slot.nameAlpha, shadowAlpha: 0.18, animated: true)
                    }
                }
            }
            animator.addCompletion { [weak self] position in
                guard let self, position == .end, self.transitionToken == token, self.activeAnimator === animator, self.showingTabs else { return }
                self.activeAnimator = nil
                self.mode = .switcher
                self.updateSwitcherDeckPositions()
                Feel.land()
            }
            activeAnimator = animator
            animator.startAnimation()
            return
        }

        var others: [(card: SafariCardView, startRect: CGRect, targetRect: CGRect, startAlpha: CGFloat, targetAlpha: CGFloat, targetNameAlpha: CGFloat, targetShadow: CGFloat, hidden: Bool)] = []
        for (idx, tab) in tabs.enumerated() where idx != centerIdx {
            guard let card = cardViews[tab.id] else { continue }
            if layout == .grid {
                let rect = gridSlot(index: idx)
                others.append((card, card.frame, rect, card.alpha, 1, 1, tab.id == activeID ? 0.16 : 0.07, false))
            } else {
                let slot = switcherSlot(index: idx, centerFloat: centerFloat, viewportLeft: viewportLeft)
                others.append((card, card.frame, slot.rect, card.alpha, slot.cardAlpha, slot.nameAlpha, 0.18, slot.hidden))
            }
        }

        let grabAnchorY = max(100, screenH - bottomInset - 32)
        var cx = activeFrame.midX
        var cy = activeFrame.midY
        var cw = activeFrame.width
        var ch = activeFrame.height
        var vx = initialVelocity.x
        var vy = initialVelocity.y * 0.55
        var vw = (screenW / grabAnchorY) * min(0, initialVelocity.y)
        var vh = (screenH / grabAnchorY) * min(0, initialVelocity.y)
        var p: CGFloat = 0
        var vp: CGFloat = 0
        let tx = targetRect.midX
        let ty = targetRect.midY
        let tw = targetRect.width
        let th = targetRect.height
        let startCorner: CGFloat = tabs.indices.contains(centerIdx) ? 22 : targetCorner
        let startNameAlpha: CGFloat = (layout == .grid) ? 0.5 : 0.6
        let targetShadow: CGFloat = (layout == .grid) ? 0.16 : 0.18
        let stiffness: CGFloat = 220
        let damping: CGFloat = 28
        let startTime = CACurrentMediaTime()
        var lastTime = startTime

        let link = CADisplayLink(target: DisplayProxy { [weak self] link in
            guard let self, self.transitionToken == token, self.mode == .animating, self.showingTabs else {
                link.invalidate()
                return
            }
            let now = CACurrentMediaTime()
            let dt = min(1.0 / 30.0, max(1.0 / 240.0, now - lastTime))
            lastTime = now
            let subDt = CGFloat(dt * 0.5)
            for _ in 0..<2 {
                vx += (stiffness * (tx - cx) - damping * vx) * subDt
                cx += vx * subDt
                vy += (stiffness * (ty - cy) - damping * vy) * subDt
                cy += vy * subDt
                vw += (stiffness * (tw - cw) - damping * vw) * subDt
                cw += vw * subDt
                vh += (stiffness * (th - ch) - damping * vh) * subDt
                ch += vh * subDt
                vp += (stiffness * (1 - p) - damping * vp) * subDt
                p += vp * subDt
            }
            let clampedP = max(0, min(1, p))
            if self.tabs.indices.contains(centerIdx), let activeCard = self.cardViews[self.tabs[centerIdx].id] {
                let rect = CGRect(x: cx - cw * 0.5, y: cy - ch * 0.5, width: max(1, cw), height: max(1, ch))
                let corner = startCorner + (targetCorner - startCorner) * clampedP
                let nameAlpha = startNameAlpha + (1 - startNameAlpha) * clampedP
                activeCard.isHidden = false
                activeCard.alpha = 1
                activeCard.applyFrame(rect, cornerRadius: corner, nameAlpha: nameAlpha, shadowAlpha: targetShadow)
            }
            for item in others {
                item.card.isHidden = item.hidden
                if item.hidden { continue }
                let r = CGRect(
                    x: item.startRect.minX + (item.targetRect.minX - item.startRect.minX) * clampedP,
                    y: item.startRect.minY + (item.targetRect.minY - item.startRect.minY) * clampedP,
                    width: item.startRect.width + (item.targetRect.width - item.startRect.width) * clampedP,
                    height: item.startRect.height + (item.targetRect.height - item.startRect.height) * clampedP
                )
                item.card.alpha = item.startAlpha + (item.targetAlpha - item.startAlpha) * clampedP
                item.card.applyFrame(r, cornerRadius: targetCorner, nameAlpha: item.targetNameAlpha * clampedP, shadowAlpha: item.targetShadow)
            }
            let settled = abs(cx - tx) < 0.4 && abs(cy - ty) < 0.4 && abs(cw - tw) < 0.4 && abs(vx) < 8 && abs(vy) < 8 && abs(vw) < 8 && abs(1 - p) < 0.005
            if settled || (now - startTime) > 1.2 {
                link.invalidate()
                if self.switcherLink === link { self.switcherLink = nil }
                self.mode = .switcher
                self.updateSwitcherDeckPositions()
                Feel.land()
            }
        }, selector: #selector(DisplayProxy.step(_:)))
        link.add(to: .main, forMode: .common)
        switcherLink = link
    }

    private func switcherSlot(index: Int, centerFloat: CGFloat, viewportLeft: CGFloat) -> (rect: CGRect, nameAlpha: CGFloat, cardAlpha: CGFloat, hidden: Bool) {
        let d = CGFloat(index) - centerFloat
        let cardW = switcherCardW
        let cardH = switcherCardH
        let offsetX: CGFloat
        if d >= 0 {
            offsetX = d * (cardW + cardGap)
        } else if d > -1 {
            offsetX = d * cardW * 0.18
        } else {
            offsetX = -cardW * 0.18 - cardW * 0.06 * (1 - exp((d + 1) * 0.8))
        }
        let scale: CGFloat = d >= 0 ? 1.0 : max(0.86, 1.0 + d * 0.045)
        let w = cardW * scale
        let h = cardH * scale
        let y = switcherRestTop + (cardH - h) * 0.5
        let nameAlpha: CGFloat = d >= 0 ? 1.0 : max(0, 1.0 + d * 1.5)
        let cardAlpha: CGFloat = 1.0
        let hidden = (d < -4.5 || d > 2.5)
        return (CGRect(x: viewportLeft + offsetX, y: y, width: w, height: h), nameAlpha, cardAlpha, hidden)
    }

    private func updateSwitcherDeckPositions(animated: Bool = false) {
        let settleT: CGFloat
        if switcherSettleStart > 0 {
            let raw = min(1, max(0, (CACurrentMediaTime() - switcherSettleStart) / 0.22))
            settleT = CGFloat(1 - pow(1 - raw, 3))
        } else {
            settleT = 1
        }
        let animateFrames = animated && settleT >= 1

        if layout == .grid {
            for (idx, tab) in tabs.enumerated() {
                guard let card = cardViews[tab.id], !card.isClosing else { continue }
                if card.superview !== scrollView { scrollView.addSubview(card) }
                card.layer.zPosition = 0
                card.interactive = true
                let rect = gridSlot(index: idx)
                let shadow: CGFloat = tab.id == activeID ? 0.16 : 0.07
                card.isHidden = false
                if settleT < 1, let from = switcherSettleFrom[tab.id] {
                    let blended = CGRect(
                        x: from.rect.minX + (rect.minX - from.rect.minX) * settleT,
                        y: from.rect.minY + (rect.minY - from.rect.minY) * settleT,
                        width: from.rect.width + (rect.width - from.rect.width) * settleT,
                        height: from.rect.height + (rect.height - from.rect.height) * settleT
                    )
                    card.alpha = from.alpha + (1 - from.alpha) * settleT
                    card.applyFrame(blended, cornerRadius: 18, nameAlpha: settleT, shadowAlpha: shadow)
                } else {
                    card.alpha = 1
                    card.applyFrame(rect, cornerRadius: 18, nameAlpha: 1, shadowAlpha: shadow, animated: animateFrames)
                }
            }
        } else {
            let step = max(1, switcherStep)
            let centerFloat = scrollView.contentOffset.x / step
            let viewportLeft = scrollView.contentOffset.x + switcherLeftMargin
            let scrollDx = scrollView.contentOffset.x - switcherSettleStartOffset

            for (idx, tab) in tabs.enumerated() {
                guard let card = cardViews[tab.id], !card.isClosing else { continue }
                if card.superview !== scrollView { scrollView.addSubview(card) }
                card.layer.zPosition = CGFloat(idx)
                card.interactive = true
                let slot = switcherSlot(index: idx, centerFloat: centerFloat, viewportLeft: viewportLeft)
                card.isHidden = slot.hidden
                if settleT < 1, let from = switcherSettleFrom[tab.id] {
                    let fromX = from.rect.minX + scrollDx
                    let rect = CGRect(
                        x: fromX + (slot.rect.minX - fromX) * settleT,
                        y: from.rect.minY + (slot.rect.minY - from.rect.minY) * settleT,
                        width: from.rect.width + (slot.rect.width - from.rect.width) * settleT,
                        height: from.rect.height + (slot.rect.height - from.rect.height) * settleT
                    )
                    card.alpha = from.alpha + (slot.cardAlpha - from.alpha) * settleT
                    card.applyFrame(
                        rect,
                        cornerRadius: 22,
                        nameAlpha: slot.nameAlpha * settleT,
                        shadowAlpha: 0.18
                    )
                } else if !slot.hidden {
                    card.alpha = slot.cardAlpha
                    card.applyFrame(
                        slot.rect,
                        cornerRadius: 22,
                        nameAlpha: slot.nameAlpha,
                        shadowAlpha: 0.18,
                        animated: animateFrames
                    )
                }
            }
        }

        if settleT >= 1 && switcherSettleStart > 0 {
            switcherSettleStart = 0
            switcherSettleFrom.removeAll()
            settleLink?.invalidate()
            settleLink = nil
        }
    }

    private func layoutSwitcher(animated: Bool) {
        let targetContentSize: CGSize
        var targetOffset: CGPoint?
        if layout == .grid {
            let cols = max(1, gridCols)
            let rows = (tabs.count + cols - 1) / cols
            let totalH = CGFloat(rows) * gridCardH + CGFloat(max(0, rows - 1)) * 12 + 8
            targetContentSize = CGSize(width: screenW, height: max(0, totalH))
            let topPad = scrollView.contentInset.top
            let visibleH = max(1, screenH - topPad - scrollView.contentInset.bottom)
            let maxOffsetY = max(-topPad, totalH - visibleH - topPad)
            if scrollView.contentOffset.y > maxOffsetY {
                targetOffset = CGPoint(x: 0, y: maxOffsetY)
            }
        } else {
            let contentW = switcherLeftMargin * 2 + CGFloat(max(0, tabs.count - 1)) * switcherStep + switcherCardW
            targetContentSize = CGSize(width: max(screenW, contentW), height: screenH)
            let maxOffset = max(0, targetContentSize.width - screenW)
            if scrollView.contentOffset.x > maxOffset {
                targetOffset = CGPoint(x: maxOffset, y: 0)
            }
        }
        if animated {
            let wasAnimating = (mode == .animating)
            var screenRects: [Tab.ID: CGRect] = [:]
            for tab in tabs {
                guard let card = cardViews[tab.id], !card.isHidden, !card.isClosing else { continue }
                let raw = (wasAnimating ? card.layer.presentation()?.frame : nil) ?? card.frame
                screenRects[tab.id] = card.superview === scrollView ? convert(raw, from: scrollView) : raw
            }
            stopActiveTransition()
            mode = .animating
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            scrollView.contentSize = targetContentSize
            scrollView.setContentOffset(targetOffset ?? scrollView.contentOffset, animated: false)
            for tab in tabs {
                guard let card = cardViews[tab.id], let rect = screenRects[tab.id] else { continue }
                if card.superview !== scrollView { scrollView.addSubview(card) }
                card.frame = scrollView.convert(rect, from: self)
                card.layoutIfNeeded()
            }
            CATransaction.commit()
            let animator = Self.makeSpringAnimator(stiffness: 280, damping: 30, initialVelocity: .zero)
            animator.addAnimations {
                self.updateSwitcherDeckPositions(animated: true)
            }
            animator.addCompletion { [weak self] position in
                guard let self, self.activeAnimator === animator else { return }
                self.activeAnimator = nil
                if position == .end && self.showingTabs {
                    self.mode = .switcher
                    self.updateSwitcherDeckPositions()
                }
            }
            activeAnimator = animator
            animator.startAnimation()
        } else {
            scrollView.contentSize = targetContentSize
            if let targetOffset {
                scrollView.contentOffset = targetOffset
            }
            updateSwitcherDeckPositions()
        }
    }

    private func animateToFullScreen(
        targetIndex: Int,
        isNewTab: Bool,
        initialVelocity: CGPoint,
        notifySwiftUI: Bool
    ) {
        let wasAnimating = (mode == .animating)
        transitionToken += 1
        let token = transitionToken
        settleLink?.invalidate()
        settleLink = nil
        switcherSettleStart = 0
        switcherSettleFrom.removeAll()
        stopActiveTransition()
        mode = .animating
        scrollView.isScrollEnabled = false
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)

        if notifySwiftUI || showingTabs {
            showingTabs = false
            onShowingTabsChange?(false, 0)
        }

        for tab in tabs {
            guard let card = cardViews[tab.id], !card.isClosing, !card.isHidden else { continue }
            card.layer.zPosition = 0
            card.interactive = false
            card.transform = .identity
            if card.superview === scrollView {
                let rawFrame = (wasAnimating ? card.layer.presentation()?.frame : nil) ?? card.frame
                let converted = convert(rawFrame, from: scrollView)
                addSubview(card)
                card.frame = converted
                card.layoutIfNeeded()
            } else if wasAnimating, let pres = card.layer.presentation()?.frame {
                card.frame = pres
                card.layoutIfNeeded()
            }
        }
        scrollView.contentInset = .zero

        let targetTab = (!isNewTab && tabs.indices.contains(targetIndex)) ? tabs[targetIndex] : nil
        let fromSwitcher = notifySwiftUI
        if isNewTab && ghostNewTabCard.isHidden {
            ghostNewTabCard.isHidden = false
            ghostNewTabCard.alpha = 1
            ghostNewTabCard.configureNewTabGhost()
            let lastCardX = tabs.indices.contains(max(0, tabs.count - 1)) ? (cardViews[tabs[max(0, tabs.count - 1)].id]?.frame.maxX ?? screenW) : screenW
            ghostNewTabCard.applyFrame(
                CGRect(x: lastCardX + cardGap, y: 0, width: screenW, height: screenH),
                cornerRadius: 40,
                nameAlpha: 0,
                shadowAlpha: 0.14
            )
        }
        let startFrame: CGRect = {
            if isNewTab {
                return ghostNewTabCard.isHidden ? CGRect(x: screenW, y: 0, width: screenW, height: screenH) : ghostNewTabCard.frame
            } else if let targetTab, let card = cardViews[targetTab.id] {
                return card.frame
            }
            return .zero
        }()
        let vNorm: CGVector
        if fromSwitcher {
            let remaining = max(0.15, startFrame.minY / max(1, switcherRestTop))
            let vProgress = max(0, min(4.5, (initialVelocity.y / 200) / remaining))
            vNorm = CGVector(dx: vProgress, dy: vProgress)
        } else {
            let targetMidX = screenW * 0.5
            let dyNorm: CGFloat = initialVelocity.y > 0
                ? max(0, min(4.0, initialVelocity.y / max(80, abs(startFrame.minY))))
                : Self.springVelocity(initialVelocity.y, from: startFrame.minY, to: 0)
            vNorm = CGVector(
                dx: Self.springVelocity(initialVelocity.x, from: startFrame.midX, to: targetMidX),
                dy: dyNorm
            )
        }
        let animator = Self.makeSpringAnimator(stiffness: 280, damping: 33, initialVelocity: vNorm)

        let selectChanged = targetTab != nil && targetTab?.id != activeID
        if let targetTab, selectChanged {
            activeID = targetTab.id
        }
        let gapW = screenW + cardGap

        animator.addAnimations {
            if isNewTab {
                let lastIdx = max(0, self.tabs.count - 1)
                if self.tabs.indices.contains(lastIdx), let lastCard = self.cardViews[self.tabs[lastIdx].id] {
                    lastCard.applyFrame(
                        CGRect(x: -gapW, y: 0, width: self.screenW, height: self.screenH),
                        cornerRadius: 40,
                        nameAlpha: 0,
                        shadowAlpha: 0,
                        animated: true
                    )
                }
                self.ghostNewTabCard.applyFrame(
                    CGRect(x: 0, y: 0, width: self.screenW, height: self.screenH),
                    cornerRadius: 40,
                    nameAlpha: 0,
                    shadowAlpha: 0,
                    animated: true
                )
            } else if fromSwitcher {
                for (idx, tab) in self.tabs.enumerated() {
                    guard let card = self.cardViews[tab.id] else { continue }
                    if idx == targetIndex {
                        card.alpha = 1
                        card.applyFrame(
                            CGRect(x: 0, y: 0, width: self.screenW, height: self.screenH),
                            cornerRadius: 40,
                            nameAlpha: 0,
                            shadowAlpha: 0,
                            animated: true
                        )
                    } else {
                        if self.layout == .grid {
                            card.applyFrame(
                                card.frame.insetBy(dx: 8, dy: 8),
                                cornerRadius: 18,
                                nameAlpha: 0,
                                shadowAlpha: 0,
                                animated: true
                            )
                        }
                        card.alpha = 0
                    }
                }
                self.ghostNewTabCard.alpha = 0
            } else {
                for (idx, tab) in self.tabs.enumerated() {
                    guard let card = self.cardViews[tab.id] else { continue }
                    let delta = CGFloat(idx - targetIndex)
                    if abs(delta) <= 1.1 {
                        if card.superview !== self { self.addSubview(card) }
                        card.isHidden = false
                        card.alpha = 1
                        card.applyFrame(
                            CGRect(x: delta * gapW, y: 0, width: self.screenW, height: self.screenH),
                            cornerRadius: 40,
                            nameAlpha: 0,
                            shadowAlpha: 0,
                            animated: true
                        )
                    } else {
                        card.alpha = 0
                    }
                }
                self.ghostNewTabCard.alpha = 0
            }
        }

        animator.addCompletion { [weak self] _ in
            guard let self, self.activeAnimator === animator else { return }
            self.activeAnimator = nil
            if isNewTab {
                self.onNewTab?()
            }
            Feel.land()
            DispatchQueue.main.async { [weak self] in self?.onActiveChange?(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                guard self.transitionToken == token, self.mode == .animating else { return }
                UIView.animate(withDuration: 0.08, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.alpha = 0
                } completion: { _ in
                    guard self.transitionToken == token, self.mode == .animating else { return }
                    for card in self.cardViews.values {
                        card.isHidden = true
                    }
                    for subview in self.subviews {
                        if let orphan = subview as? SafariCardView, orphan !== self.ghostNewTabCard, !self.cardViews.values.contains(where: { $0 === orphan }) {
                            orphan.removeFromSuperview()
                        }
                    }
                    self.ghostNewTabCard.isHidden = true
                    self.mode = .idle
                    self.isHidden = true
                    self.alpha = 1
                }
            }
        }

        if let targetTab, let card = cardViews[targetTab.id] {
            card.layer.zPosition = 1000
            bringSubviewToFront(card)
        }
        if isNewTab {
            bringSubviewToFront(ghostNewTabCard)
        }

        activeAnimator = animator
        animator.startAnimation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self, self.transitionToken == token else { return }
            targetTab?.wake()
            if let targetTab, selectChanged {
                self.onSelectTab?(targetTab)
            }
        }
    }

    // MARK: - Switcher Card Actions

    private func pickCard(_ tab: Tab) {
        guard (mode == .switcher || (mode == .animating && showingTabs)), let idx = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        Feel.tick()
        animateToFullScreen(targetIndex: idx, isNewTab: false, initialVelocity: .zero, notifySwiftUI: true)
    }

    private func closeCard(_ tab: Tab) {
        guard mode == .switcher || (mode == .animating && showingTabs) else { return }
        Feel.tick()
        if let card = cardViews[tab.id], card.superview === scrollView {
            let centerInStage = convert(card.center, from: scrollView)
            addSubview(card)
            card.center = centerInStage
        }
        let delay: TimeInterval = tabs.count <= 1 ? 0.22 : 0.04
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.onCloseTab?(tab)
        }
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard mode == .switcher, pullStartRect == .zero else { return }
        if layout == .deck {
            updateSwitcherDeckPositions()
            let idx = Int((scrollView.contentOffset.x / max(1, switcherStep)).rounded())
            if let last = lastScrollTickIndex, last != idx {
                Feel.tick()
            }
            lastScrollTickIndex = idx
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard (mode == .switcher || (mode == .animating && showingTabs)), !tabs.isEmpty, layout != .list else { return }
        if mode == .animating && showingTabs {
            switcherSettleFrom.removeAll()
            for tab in tabs {
                guard let card = cardViews[tab.id] else { continue }
                let pres = card.layer.presentation()
                let rect = pres?.frame ?? card.frame
                let alpha = CGFloat(pres?.opacity ?? Float(card.alpha))
                switcherSettleFrom[tab.id] = (rect: rect, alpha: alpha)
                card.frame = rect
                card.alpha = alpha
            }
            switcherSettleStartOffset = scrollView.contentOffset.x
            switcherSettleStart = CACurrentMediaTime()
            stopActiveTransition()
            mode = .switcher
            settleLink?.invalidate()
            let link = CADisplayLink(target: DisplayProxy { [weak self] link in
                guard let self, self.mode == .switcher, self.switcherSettleStart > 0 else {
                    link.invalidate()
                    return
                }
                self.updateSwitcherDeckPositions()
            }, selector: #selector(DisplayProxy.step(_:)))
            link.add(to: .main, forMode: .common)
            settleLink = link
        }
        if layout == .deck {
            scrollDragStartIndex = max(0, min(tabs.count - 1, Int((scrollView.contentOffset.x / max(1, switcherStep)).rounded())))
        }
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        guard layout == .deck, (mode == .switcher || (mode == .animating && showingTabs)), !tabs.isEmpty else { return }
        let step = max(1, switcherStep)
        let raw = targetContentOffset.pointee.x / step
        let maxIdx = CGFloat(max(0, tabs.count - 1))
        var snapped = max(0, min(maxIdx, raw.rounded()))
        if Int(snapped) == scrollDragStartIndex && abs(velocity.x) > 0.14 {
            let dir = velocity.x > 0 ? 1 : -1
            snapped = max(0, min(maxIdx, CGFloat(scrollDragStartIndex + dir)))
        }
        targetContentOffset.pointee.x = snapped * step
    }

    // MARK: - Pull Down to Dismiss Switcher

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pullDownPan, (mode == .switcher || (mode == .animating && showingTabs)), layout == .deck else { return false }
        let v = pullDownPan.velocity(in: self)
        return v.y > abs(v.x) * 1.5 && v.y > 0
    }

    private func freezePresentationFrames() {
        for tab in tabs {
            guard let card = cardViews[tab.id] else { continue }
            if let pres = card.layer.presentation()?.frame {
                card.frame = pres
            }
        }
    }

    private func beginPullDown(fromPill: Bool) {
        let wasAnimating = (mode == .animating)
        scrollView.isScrollEnabled = false
        scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        if layout == .list {
            pullStartIndex = activeIndex
            pullStartRect = CGRect(x: switcherLeftMargin, y: switcherRestTop, width: switcherCardW, height: switcherCardH)
            if tabs.indices.contains(pullStartIndex), let card = cardViews[tabs[pullStartIndex].id] {
                if card.superview !== self { addSubview(card) }
                card.isHidden = false
                card.alpha = 1
                card.layer.zPosition = 1000
                card.applyFrame(pullStartRect, cornerRadius: 22, nameAlpha: 1, shadowAlpha: 0.18)
                bringSubviewToFront(card)
            }
            return
        }
        if fromPill || wasAnimating || layout == .grid {
            pullStartIndex = (wasAnimating || layout == .grid) ? activeIndex : max(0, min(tabs.count - 1, Int((scrollView.contentOffset.x / max(1, switcherStep)).rounded())))
        } else {
            let touchPoint = pullDownPan.location(in: self)
            if let hitIdx = tabs.indices.reversed().first(where: { idx in
                guard let card = cardViews[tabs[idx].id], !card.isHidden, !card.isClosing, card.alpha > 0.05 else { return false }
                let rect = card.superview === scrollView ? convert(card.frame, from: scrollView) : card.frame
                return rect.contains(touchPoint)
            }) {
                pullStartIndex = hitIdx
            } else {
                pullStartIndex = max(0, min(tabs.count - 1, Int((scrollView.contentOffset.x / max(1, switcherStep)).rounded())))
            }
        }
        if tabs.indices.contains(pullStartIndex), let card = cardViews[tabs[pullStartIndex].id] {
            card.transform = .identity
            card.layer.zPosition = 1000
            if card.superview === scrollView {
                let rawFrame = (wasAnimating ? card.layer.presentation()?.frame : nil) ?? card.frame
                let converted = convert(rawFrame, from: scrollView)
                addSubview(card)
                card.frame = converted
                card.layoutIfNeeded()
            } else if let pres = card.layer.presentation()?.frame {
                card.frame = pres
                card.layoutIfNeeded()
            }
            pullStartRect = card.frame
            bringSubviewToFront(card)
        } else {
            pullStartRect = CGRect(x: switcherLeftMargin, y: switcherRestTop, width: switcherCardW, height: switcherCardH)
        }
    }

    private func updatePullDown(dy: CGFloat) {
        let t = min(1, max(0, dy / 200))
        let rect = CGRect(
            x: pullStartRect.minX + (0 - pullStartRect.minX) * t,
            y: pullStartRect.minY + (0 - pullStartRect.minY) * t,
            width: pullStartRect.width + (screenW - pullStartRect.width) * t,
            height: pullStartRect.height + (screenH - pullStartRect.height) * t
        )
        let startCorner: CGFloat = (layout == .grid) ? 18 : 22
        let radius: CGFloat = startCorner + (40 - startCorner) * t
        if tabs.indices.contains(pullStartIndex), let card = cardViews[tabs[pullStartIndex].id] {
            card.applyFrame(
                rect,
                cornerRadius: radius,
                nameAlpha: max(0, 1 - t * 2),
                shadowAlpha: 0.18 * (1 - t)
            )
        }
    }

    private func endPullDown(dy: CGFloat, vy: CGFloat) {
        let targetIdx = pullStartIndex
        pullStartRect = .zero
        if dy + Self.projectFast(vy) > 70 {
            animateToFullScreen(targetIndex: targetIdx, isNewTab: false, initialVelocity: CGPoint(x: 0, y: vy), notifySwiftUI: true)
        } else if layout == .list {
            let activeFrame = tabs.indices.contains(targetIdx) ? (cardViews[tabs[targetIdx].id]?.frame ?? .zero) : .zero
            let endRect = listFlickRect(from: activeFrame, velocity: CGPoint(x: 0, y: vy))
            let vNorm = CGVector(
                dx: 0,
                dy: Self.springVelocity(vy, from: activeFrame.midY, to: endRect.midY, maxMag: 4.5)
            )
            let animator = Self.makeSpringAnimator(stiffness: 220, damping: 28, initialVelocity: vNorm)
            animator.addAnimations {
                if self.tabs.indices.contains(targetIdx), let card = self.cardViews[self.tabs[targetIdx].id] {
                    card.applyFrame(endRect, cornerRadius: 28, nameAlpha: 0, shadowAlpha: 0, animated: true)
                    card.alpha = 0
                }
            }
            animator.addCompletion { [weak self] _ in
                guard let self else { return }
                if self.activeAnimator === animator { self.activeAnimator = nil }
                self.isHidden = true
                self.alpha = 1
                DispatchQueue.main.async { [weak self] in self?.onActiveChange?(false) }
            }
            activeAnimator = animator
            animator.startAnimation()
        } else {
            configureScrollViewForLayout(centerIndex: targetIdx)
            var dyNorm: CGFloat = 0
            if tabs.indices.contains(targetIdx), let card = cardViews[tabs[targetIdx].id] {
                card.layer.zPosition = (layout == .grid) ? 0 : CGFloat(targetIdx)
                if card.superview === self {
                    let inScroll = scrollView.convert(card.frame, from: self)
                    scrollView.addSubview(card)
                    card.frame = inScroll
                }
                let targetRect = (layout == .grid)
                    ? gridSlot(index: targetIdx)
                    : switcherSlot(index: targetIdx, centerFloat: CGFloat(targetIdx), viewportLeft: scrollView.contentOffset.x + switcherLeftMargin).rect
                dyNorm = Self.springVelocity(vy, from: card.frame.midY, to: targetRect.midY)
            }
            let animator = Self.makeSpringAnimator(stiffness: 360, damping: 34, initialVelocity: CGVector(dx: 0, dy: dyNorm))
            animator.addAnimations {
                self.updateSwitcherDeckPositions()
            }
            animator.addCompletion { [weak self] _ in
                guard let self else { return }
                if self.activeAnimator === animator { self.activeAnimator = nil }
                self.scrollView.isScrollEnabled = true
            }
            activeAnimator = animator
            animator.startAnimation()
        }
    }

    @objc private func handlePullDown(_ recognizer: UIPanGestureRecognizer) {
        guard mode == .switcher || (mode == .animating && showingTabs) else { return }
        let dy = max(0, recognizer.translation(in: self).y)
        let vy = recognizer.velocity(in: self).y

        switch recognizer.state {
        case .began:
            if mode == .animating {
                freezePresentationFrames()
                stopActiveTransition()
                mode = .switcher
            }
            beginPullDown(fromPill: false)
        case .changed:
            updatePullDown(dy: dy)
        case .ended, .cancelled, .failed:
            endPullDown(dy: dy, vy: vy)
        default:
            break
        }
    }
}

private final class DisplayProxy: NSObject {
    let tick: (CADisplayLink) -> Void
    init(_ tick: @escaping (CADisplayLink) -> Void) { self.tick = tick }
    @objc func step(_ link: CADisplayLink) { tick(link) }
}

@MainActor
private final class SafariCardView: UIView, UIGestureRecognizerDelegate {
    var onTap: (() -> Void)?
    var onClose: (() -> Void)?
    var interactive = false
    var isClosing = false
    var style: StageLayout = .deck

    private let titleRow = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let cardContainer = UIView()
    private let imageView = UIImageView()
    private let centerSymbol = UIImageView()
    private let closeButton = UIButton(type: .system)
    private let closePill = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let closeIcon = UIImageView()

    private var panRecognizer: UIPanGestureRecognizer!
    private var tapRecognizer: UITapGestureRecognizer!
    private var swipeOffset: CGFloat = 0
    private var crossedClose = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        titleRow.clipsToBounds = true
        addSubview(titleRow)

        iconView.contentMode = .scaleAspectFit
        iconView.layer.cornerRadius = 3
        iconView.clipsToBounds = true
        titleRow.addSubview(iconView)

        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = UIColor(Palette.ink)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleRow.addSubview(titleLabel)

        cardContainer.backgroundColor = UIColor(Palette.ground)
        cardContainer.layer.cornerCurve = .continuous
        cardContainer.layer.borderWidth = 0.5
        cardContainer.clipsToBounds = true
        cardContainer.isAccessibilityElement = true
        cardContainer.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "Close Tab")) { [weak self] _ in
                self?.handleCloseTap()
                return true
            }
        ]
        addSubview(cardContainer)

        imageView.contentMode = .scaleToFill
        imageView.clipsToBounds = true
        cardContainer.addSubview(imageView)

        centerSymbol.contentMode = .scaleAspectFit
        centerSymbol.tintColor = UIColor(Palette.muted)
        centerSymbol.isHidden = true
        cardContainer.addSubview(centerSymbol)

        closePill.isUserInteractionEnabled = false
        closePill.layer.cornerRadius = 11
        closePill.clipsToBounds = true
        closeButton.addSubview(closePill)
        let xConfig = UIImage.SymbolConfiguration(pointSize: 9.5, weight: .bold)
        closeIcon.image = UIImage(systemName: "xmark", withConfiguration: xConfig)
        closeIcon.tintColor = UIColor(Palette.ink)
        closeIcon.alpha = 0.75
        closeIcon.contentMode = .center
        closePill.contentView.addSubview(closeIcon)
        closeButton.accessibilityLabel = String(localized: "Close Tab")
        closeButton.addTarget(self, action: #selector(handleCloseTap), for: .touchUpInside)
        closeButton.isHidden = true
        addSubview(closeButton)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 6)
        layer.shadowRadius = 16
        layer.shadowOpacity = 0

        tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tapRecognizer)

        panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handleClosePan(_:)))
        panRecognizer.delegate = self
        addGestureRecognizer(panRecognizer)
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateLive(_ live: Bool) {
        titleLabel.font = .systemFont(ofSize: 12.5, weight: live ? .semibold : .regular)
        titleLabel.textColor = live ? UIColor(Palette.ink) : UIColor(Palette.muted)
        cardContainer.accessibilityTraits = live ? [.button, .selected] : .button
    }

    func configure(tab: Tab, live: Bool, hidden: Bool) {
        updateLive(live)
        let nextTitle = hidden ? String(localized: "Private tab") : tab.label
        if titleLabel.text != nextTitle { titleLabel.text = nextTitle }
        cardContainer.accessibilityLabel = nextTitle
        accessibilityElements = (style == .grid) ? [cardContainer, closeButton] : [cardContainer]
        let nextIcon = hidden ? UIImage(systemName: "eyeglasses") : tab.icon
        if iconView.image !== nextIcon { iconView.image = nextIcon }
        iconView.isHidden = (nextIcon == nil)

        if hidden {
            if imageView.image != nil { imageView.image = nil }
            cardContainer.backgroundColor = UIColor(Palette.wash)
            centerSymbol.image = UIImage(systemName: "lock.fill")
            centerSymbol.isHidden = false
        } else if tab.isBlank {
            if imageView.image != nil { imageView.image = nil }
            cardContainer.backgroundColor = UIColor(Palette.wash)
            centerSymbol.image = UIImage(systemName: "plus")
            centerSymbol.isHidden = false
        } else if let snap = tab.snapshot {
            if imageView.image !== snap {
                imageView.image = snap
                setNeedsLayout()
            }
            cardContainer.backgroundColor = UIColor(Palette.ground)
            centerSymbol.isHidden = true
        } else {
            if imageView.image != nil { imageView.image = nil }
            cardContainer.backgroundColor = UIColor(Palette.wash)
            if centerSymbol.image !== tab.icon { centerSymbol.image = tab.icon }
            centerSymbol.isHidden = (tab.icon == nil)
        }
    }

    func configureNewTabGhost() {
        titleLabel.text = String(localized: "New tab")
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        titleLabel.textColor = UIColor(Palette.ink)
        cardContainer.accessibilityLabel = titleLabel.text
        iconView.image = UIImage(systemName: "plus")
        iconView.isHidden = false
        imageView.image = nil
        cardContainer.backgroundColor = UIColor(Palette.wash)
        centerSymbol.image = UIImage(systemName: "plus")
        centerSymbol.isHidden = false
    }

    private var lastAppliedSize: CGSize = .zero
    private var lastAppliedCorner: CGFloat = -1
    private var lastAppliedStyle: StageLayout = .deck

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previous) {
            cardContainer.layer.borderColor = UIColor(Palette.faint.opacity(0.3)).resolvedColor(with: traitCollection).cgColor
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rect = bounds
        cardContainer.frame = rect
        cardContainer.layer.borderColor = UIColor(Palette.faint.opacity(0.3)).resolvedColor(with: traitCollection).cgColor
        if style == .grid {
            titleRow.frame = CGRect(x: 4, y: rect.height + 7, width: max(0, rect.width - 8), height: 19)
            closeButton.frame = CGRect(x: rect.width - 44, y: 0, width: 44, height: 44)
            closePill.frame = CGRect(x: 11, y: 11, width: 22, height: 22)
            closeIcon.frame = closePill.bounds
        } else {
            titleRow.frame = CGRect(x: 4, y: -30, width: max(0, rect.width - 8), height: 24)
        }
        let rowH = titleRow.bounds.height
        if iconView.isHidden {
            titleLabel.frame = titleRow.bounds
        } else {
            iconView.frame = CGRect(x: 0, y: (rowH - 14) * 0.5, width: 14, height: 14)
            titleLabel.frame = CGRect(x: 20, y: 0, width: max(0, titleRow.bounds.width - 20), height: rowH)
        }
        if let img = imageView.image, img.size.width > 0 {
            let imgH = rect.width * img.size.height / img.size.width
            imageView.frame = CGRect(x: 0, y: 0, width: rect.width, height: max(rect.height, imgH))
        } else {
            imageView.frame = cardContainer.bounds
        }
        centerSymbol.frame = CGRect(x: (rect.width - 28) / 2, y: (rect.height - 28) / 2, width: 28, height: 28)
    }

    func applyFrame(
        _ rect: CGRect,
        cornerRadius: CGFloat,
        nameAlpha: CGFloat,
        shadowAlpha: CGFloat,
        animated: Bool = false
    ) {
        let sizeChanged = abs(cardContainer.frame.width - rect.width) > 0.25
            || abs(cardContainer.frame.height - rect.height) > 0.25
            || abs(lastAppliedSize.width - rect.width) > 0.25
            || abs(lastAppliedSize.height - rect.height) > 0.25
        let cornerChanged = abs(lastAppliedCorner - cornerRadius) > 0.1
        let styleChanged = lastAppliedStyle != style
        frame = rect
        titleRow.alpha = nameAlpha
        closeButton.isHidden = (style != .grid)
        closeButton.isUserInteractionEnabled = interactive
        closeButton.alpha = nameAlpha
        layer.shadowOpacity = Float(shadowAlpha)
        guard sizeChanged || cornerChanged || styleChanged else { return }
        lastAppliedSize = rect.size
        lastAppliedCorner = cornerRadius
        lastAppliedStyle = style
        let disableImplicit = !animated
        if disableImplicit {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
        }
        cardContainer.layer.cornerRadius = cornerRadius
        setNeedsLayout()
        layoutIfNeeded()
        layer.shadowPath = disableImplicit ? UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius).cgPath : nil
        if disableImplicit {
            CATransaction.commit()
        }
    }

    @objc private func handleTap() {
        guard interactive else { return }
        onTap?()
    }

    @objc private func handleCloseTap() {
        guard interactive else { return }
        interactive = false
        isClosing = true
        closeButton.isUserInteractionEnabled = false
        onClose?()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if reduceMotion {
            removeFromSuperview()
            return
        }
        let anim = UIViewPropertyAnimator(duration: 0.16, curve: .easeOut) {
            self.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
            self.alpha = 0
        }
        anim.addCompletion { [weak self] _ in
            self?.removeFromSuperview()
        }
        anim.startAnimation()
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panRecognizer, interactive else { return false }
        let v = panRecognizer.velocity(in: self)
        if style == .grid {
            return v.x < 0 && abs(v.x) > abs(v.y) * 1.5
        }
        return v.y < 0 && abs(v.y) > abs(v.x) * 1.5
    }

    @objc private func handleClosePan(_ recognizer: UIPanGestureRecognizer) {
        guard interactive else { return }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if style == .grid {
            let x = recognizer.translation(in: self).x
            let vx = recognizer.velocity(in: self).x
            let reach: CGFloat = 90
            switch recognizer.state {
            case .began:
                crossedClose = false
            case .changed:
                let clamped = x < 0 ? x : x * 0.15
                swipeOffset = clamped
                let past = -clamped > reach
                if past != crossedClose {
                    crossedClose = past
                    Feel.tick()
                }
                transform = CGAffineTransform(translationX: clamped, y: 0)
                alpha = max(0.25, 1 + min(0, clamped) / 260)
            case .ended, .cancelled, .failed:
                if x + Motion.project(vx) * 0.35 < -reach {
                    interactive = false
                    isClosing = true
                    closeButton.isUserInteractionEnabled = false
                    onClose?()
                    let targetX = -max(420, (superview?.bounds.width ?? 420) + frame.maxX)
                    let dist = targetX - swipeOffset
                    let vNorm = abs(dist) > 1 ? max(-6, min(6, vx / dist)) : 0
                    let anim = reduceMotion
                        ? UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
                        : UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: 1, stiffness: 320, damping: 32, initialVelocity: CGVector(dx: vNorm, dy: 0)))
                    anim.addAnimations {
                        if !reduceMotion {
                            self.transform = CGAffineTransform(translationX: targetX, y: 0)
                        }
                        self.alpha = 0
                    }
                    anim.addCompletion { [weak self] _ in
                        self?.removeFromSuperview()
                    }
                    anim.startAnimation()
                } else {
                    let vNorm = abs(swipeOffset) > 1 ? max(-0.4, min(4.0, -vx / swipeOffset)) : 0
                    let anim = reduceMotion
                        ? UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
                        : UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: 1, stiffness: 360, damping: 34, initialVelocity: CGVector(dx: vNorm, dy: 0)))
                    anim.addAnimations {
                        self.transform = .identity
                        self.alpha = 1
                    }
                    anim.startAnimation()
                    swipeOffset = 0
                }
            default:
                break
            }
            return
        }

        let y = recognizer.translation(in: self).y
        let vy = recognizer.velocity(in: self).y
        let h = max(1, bounds.height)

        switch recognizer.state {
        case .began:
            crossedClose = false
        case .changed:
            let clamped = y < 0 ? y : y * 0.1
            swipeOffset = clamped
            let past = clamped < -h * 0.25
            if past != crossedClose {
                crossedClose = past
                Feel.tick()
            }
            transform = CGAffineTransform(translationX: 0, y: clamped)
            alpha = max(0, 1 + min(0, clamped) / (h * 1.4))
        case .ended, .cancelled, .failed:
            let landing = y + Motion.project(vy) * 0.35
            if landing < -h * 0.25 {
                interactive = false
                isClosing = true
                onClose?()
                let targetY = -h * 1.4
                let dist = targetY - swipeOffset
                let vNorm = abs(dist) > 1 ? max(-6, min(6, vy / dist)) : 0
                let anim = reduceMotion
                    ? UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
                    : UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: 1, stiffness: 320, damping: 32, initialVelocity: CGVector(dx: 0, dy: vNorm)))
                anim.addAnimations {
                    if !reduceMotion {
                        self.transform = CGAffineTransform(translationX: 0, y: targetY)
                    }
                    self.alpha = 0
                }
                anim.addCompletion { [weak self] _ in
                    self?.removeFromSuperview()
                }
                anim.startAnimation()
            } else {
                let vNorm = abs(swipeOffset) > 1 ? max(-0.4, min(4.0, -vy / swipeOffset)) : 0
                let anim = reduceMotion
                    ? UIViewPropertyAnimator(duration: 0.14, curve: .easeOut)
                    : UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: 1, stiffness: 360, damping: 34, initialVelocity: CGVector(dx: 0, dy: vNorm)))
                anim.addAnimations {
                    self.transform = .identity
                    self.alpha = 1
                }
                anim.startAnimation()
                swipeOffset = 0
            }
        default:
            break
        }
    }
}
