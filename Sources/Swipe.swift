import UIKit
import WebKit

// A swipe anywhere on a page goes back (to the right) or forward (to the
// left), as in Lens, when "Swipe anywhere to go back" is on. WebKit's own
// swipe from the edge stays as it is; this one starts away from the edges.
// A round button comes in from the side with the finger, and fills once
// letting go would go: a tick there, as everywhere a drag crosses its line.
// A page that moves sideways itself (one wider than the screen, scrolled
// away from its edge) keeps its swipe.

final class Swiper: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    /// How far the finger goes before letting go goes back.
    private let reach: CGFloat = 110
    /// From each edge, left to WebKit's own swipe.
    private let edge: CGFloat = 28

    private weak var web: WKWebView?
    private let bubble = SwipeBubble()
    private var back = true
    private var crossed = false

    init(web: WKWebView) {
        self.web = web
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(moved))
        delegate = self
        cancelsTouchesInView = false
        maximumNumberOfTouches = 1
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let web, MainActor.assumeIsolated({ Prefs.shared.swipeAnywhere }) else { return false }
        let speed = velocity(in: web)
        // Clearly sideways, not a scroll on its way down that leans.
        guard abs(speed.x) > abs(speed.y) * 1.6, abs(speed.x) > 120 else { return false }
        let start = location(in: web).x - translation(in: web).x
        guard start > edge, start < web.bounds.width - edge else { return false }
        back = speed.x > 0
        guard back ? web.canGoBack : web.canGoForward else { return false }
        // A page wider than the screen moves itself, until its edge.
        let scroll = web.scrollView
        let wide = scroll.contentSize.width > scroll.bounds.width + 1
        if wide {
            let left = scroll.contentOffset.x <= -scroll.adjustedContentInset.left + 1
            let right = scroll.contentOffset.x + scroll.bounds.width >= scroll.contentSize.width + scroll.adjustedContentInset.right - 1
            if back ? !left : !right { return false }
        }
        return true
    }

    /// The page still scrolls under it; only taps and the page's own
    /// recognisers are left alone.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func moved() {
        guard let web else { return }
        let travel = translation(in: web).x * (back ? 1 : -1)
        switch state {
        case .began:
            crossed = false
            bubble.place(in: web, back: back)
        case .changed:
            let past = travel >= reach
            if past != crossed {
                crossed = past
                Feel.cross()
            }
            bubble.follow(max(0, travel) / reach)
        case .ended:
            let speed = velocity(in: web).x * (back ? 1 : -1)
            // A quick flick goes too, short of the line.
            let goes = travel >= reach || (travel > reach * 0.45 && speed > 700)
            if goes {
                Feel.tick()
                if back { web.goBack() } else { web.goForward() }
            }
            bubble.leave(went: goes)
        default:
            bubble.leave(went: false)
        }
    }
}

/// The round button the swipe brings in from the side: a chevron on glass,
/// filled once letting go would go.
final class SwipeBubble: UIView {
    private let size: CGFloat = 44
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let fill = UIView()
    private let arrow = UIImageView()
    private var back = true

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        bounds = CGRect(x: 0, y: 0, width: size, height: size)
        for view in [glass, fill] as [UIView] {
            view.frame = bounds
            view.layer.cornerRadius = size / 2
            view.layer.cornerCurve = .continuous
            view.clipsToBounds = true
            addSubview(view)
        }
        fill.backgroundColor = .label
        fill.alpha = 0
        arrow.frame = bounds.insetBy(dx: 12, dy: 12)
        arrow.contentMode = .scaleAspectFit
        addSubview(arrow)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 3)
        alpha = 0
    }

    required init?(coder: NSCoder) { fatalError() }

    func place(in web: UIView, back: Bool) {
        self.back = back
        layer.removeAllAnimations()
        if superview !== web { web.addSubview(self) }
        web.bringSubviewToFront(self)
        let symbol = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        arrow.image = UIImage(systemName: back ? "chevron.left" : "chevron.right", withConfiguration: symbol)
        arrow.tintColor = .label
        fill.alpha = 0
        follow(0)
    }

    /// 0 at the start, 1 at the line; past it, it slows down.
    func follow(_ t: CGFloat) {
        guard let web = superview else { return }
        let eased = t <= 1 ? t : 1 + (t - 1) * 0.15
        let hidden = -size / 2
        let shown: CGFloat = 26 + size / 2
        let x = hidden + (shown - hidden) * min(eased, 1.2)
        center = CGPoint(x: back ? x : web.bounds.width - x, y: web.bounds.midY)
        alpha = min(1, t * 2.5)
        let on = t >= 1
        let scale: CGFloat = on ? 1.08 : 0.86 + 0.14 * min(t, 1)
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.fill.alpha = on ? 1 : 0
            self.arrow.tintColor = on ? .systemBackground : .label
            self.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    /// Let go: forward with the page when it goes, back into the edge when not.
    func leave(went: Bool) {
        guard let web = superview else { return }
        let x: CGFloat = went ? 60 + size / 2 : -size / 2
        UIView.animate(withDuration: went ? 0.28 : 0.24, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.center.x = self.back ? x : web.bounds.width - x
            self.alpha = 0
            self.transform = CGAffineTransform(scaleX: went ? 1.1 : 0.8, y: went ? 1.1 : 0.8)
        } completion: { _ in
            if self.alpha == 0 { self.removeFromSuperview() }
        }
    }
}
