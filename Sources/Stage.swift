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
    /// Animated together with `walk` so 2D drags and releases stay on one curve.
    var progress: CGFloat
    var walk: CGFloat = 0
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, walk) }
        set { progress = newValue.first; walk = newValue.second }
    }
    let screen: CGSize
    /// Where the page starts across: past the Duo's rail when it is on the
    /// left.
    var x0: CGFloat = 0
    var from: CGRect? = nil
    var fromLift: CGFloat = 0
    let target: CGRect
    /// Whose page it is: its name comes down under it, to where it sits
    /// under the card.
    var tab: Tab?
    /// Neighbor tabs shown beside the page while dragging in 2D.
    var left: Tab? = nil
    var right: Tab? = nil
    /// True while dragging freely in 2D (or settling sideways/back) before
    /// handing off to the card-slot target.
    var free: Bool = false
    /// Active neighbor peek side (`-1` left, `0` none, `1` right) and landing state.
    var peekSide: Int = 0
    var landing: Bool = false
    var landingSpan: CGFloat = 60
    /// Large cards wear their name over them, left-aligned.
    var nameAbove = false

    private static func sideAway(walk: CGFloat, screen: CGSize, span: CGFloat) -> CGFloat {
        let reach = screen.width + Metrics.gap
        let enterT = min(1, abs(walk) / 80)
        let exitT = min(1, max(0, reach - abs(walk)) / max(80, span))
        let t = min(enterT, exitT)
        return t * t * (3 - 2 * t)
    }

    /// Shared 2D thumb-anchored geometry for `free` dragging and release handoff.
    static func freeRect(walk: CGFloat, lift: CGFloat, screen: CGSize, x0: CGFloat, span: CGFloat = 60) -> CGRect {
        let up = max(0, lift * 200)
        let grabAnchorY = max(100, screen.height - 90)
        let thumbY = grabAnchorY - up
        let topLimit = min(60, up * 0.45)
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
        let away = Self.sideAway(walk: walk, screen: screen, span: span)
        let sideScale = 1.0 - 0.04 * away
        let scale = min(verticalScale, sideScale)
        let w = screen.width * scale
        let h = screen.height * scale
        let x = x0 + (screen.width - w) * 0.5 + walk
        let hVert = screen.height * verticalScale
        let anchorRatio = grabAnchorY / max(1, screen.height)
        let rawTop = thumbY - anchorRatio * hVert
        let thumbTop = rawTop >= topLimit ? rawTop : topLimit - 6 * (1 - exp(-(topLimit - rawTop) / 40))
        let restY = screen.height * (1 - sideScale) * 0.5
        let y = max(restY, thumbTop)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    var body: some View {
        let span = landing ? landingSpan : 60
        let rect = free ? Self.freeRect(walk: walk, lift: progress, screen: screen, x0: x0, span: span) : .zero
        let rawP = max(0, min(1, progress))
        let p = free ? 0 : (from == nil ? rawP : max(0, min(1, (rawP - fromLift) / max(0.01, 1 - fromLift))))
        let noTarget = target.width <= 10
        let start = from ?? CGRect(x: x0, y: 0, width: screen.width, height: screen.height)
        let startScale = start.width / max(1, screen.width)
        let end = noTarget ? startScale * 0.88 : target.width / max(1, screen.width)
        let scale = free ? rect.width / max(1, screen.width) : startScale + (end - startScale) * p
        let startCut = start.height / max(0.01, startScale)
        let cut = noTarget ? screen.height : target.height / max(0.01, end)
        let height = free ? screen.height : startCut + (cut - startCut) * p
        let endX = noTarget ? start.minX + (start.width - screen.width * end) * 0.5 : target.minX
        let endY = noTarget ? start.minY + (start.height - screen.height * end) * 0.5 : target.minY
        let ox = free ? rect.minX : start.minX + (endX - start.minX) * p
        let oy = free ? rect.minY : start.minY + (endY - start.minY) * p
        let fade = (!free && noTarget) ? Double(1 - p) : 1
        let gap = Metrics.gap * scale
        let showRight = peekSide == 1 || landing
        let showLeft = peekSide == -1 || landing
        let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)

        ZStack(alignment: .topLeading) {
            if free, walk < 0 {
                Card(tab: right, top: top, edges: [])
                    .frame(width: screen.width, height: screen.height)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(showRight ? 0.12 : 0), radius: 18, y: 6)
                    .scaleEffect(scale, anchor: .topLeading)
                    .opacity(showRight ? 1 : 0)
                    .offset(x: rect.maxX + gap + (showRight ? 0 : 56), y: rect.minY)
                    .animation(Motion.quick, value: peekSide)
            }
            if free, walk > 0 {
                Card(tab: left, top: top, edges: [])
                    .frame(width: screen.width, height: screen.height)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(showLeft ? 0.12 : 0), radius: 18, y: 6)
                    .scaleEffect(scale, anchor: .topLeading)
                    .opacity(showLeft ? 1 : 0)
                    .offset(x: rect.minX - gap - rect.width + (showLeft ? 0 : -56), y: rect.minY)
                    .animation(Motion.quick, value: peekSide)
            }

            ZStack(alignment: .top) {
                Palette.ground
                if let image, image.size.width > 0 {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: screen.width, height: screen.width * image.size.height / image.size.width)
                }
                if free {
                    if progress < 0.25 {
                        Band(tint: tint, height: top).opacity(Double(1 - progress * 4))
                    }
                } else if from == nil, p < 0.25 {
                    Band(tint: tint, height: top).opacity(Double(1 - p * 4))
                }
            }
            .frame(width: screen.width, height: height, alignment: .top)
            .clipShape(shape)
            .shadow(color: .black.opacity(free ? 0.14 : 0.14 * Double(from == nil ? p : 1)), radius: 16, y: 5)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: ox, y: oy)
            .opacity(fade)
            .overlay(alignment: .topLeading) {
                if !free, !noTarget, let tab {
                    if nameAbove {
                        CardName(tab: tab, live: true)
                            .frame(width: target.width, height: 30, alignment: .leading)
                            .offset(x: ox, y: oy - 30)
                            .opacity(Double(max(0, min(1, (p - 0.15) / 0.6))))
                    } else {
                        CardName(tab: tab, live: true)
                            .frame(width: target.width)
                            .offset(x: ox + (screen.width * scale - target.width) / 2,
                                    y: oy + height * scale + 7)
                            .opacity(Double(max(0, min(1, (p - 0.15) / 0.6))))
                    }
                }
            }
            .transaction { $0.animation = nil }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
