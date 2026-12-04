import SwiftUI

// The same palette as the Mac. Two apps that share a look should share the
// numbers that make it, not approximate each other. Each one is a white level
// for light and for dark, as on the Mac (Design.swift there).
enum Palette {
    static let ground = tone(1, 0.11)
    static let ink = tone(0.09, 0.93)
    static let muted = tone(0.55, 0.58)
    static let faint = tone(0.83, 0.32)
    /// A choice that can't be made now, on glass: still read, plainly off.
    static let off = tone(0.58, 0.44)
    static let hairline = tone(0.91, 0.20)
    static let wash = tone(0.937, 0.175)
    static let pinLive = tone(0.90, 0.21)
    static let hover = tone(0.965, 0.15)
    /// What shows between and behind pages.
    static let backdrop = tone(0.86, 0.04)

    static func tone(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? dark : light, alpha: 1)
        })
    }
}

/// The Mac's three curves, and the one way a gesture hands its speed to them.
enum Motion {
    /// Things that move between two places.
    static let glide = Animation.spring(response: 0.34, dampingFraction: 0.82)
    /// Things that arrive or leave.
    static let settle = Animation.spring(response: 0.30, dampingFraction: 0.86)
    /// Things that make room for each other, with a little give: cards
    /// closing up the gap one left.
    static let bouncy = Animation.spring(response: 0.38, dampingFraction: 0.74)
    /// Fades.
    static let quick = Animation.easeOut(duration: 0.14)

    /// A glide that starts at the finger's speed. `velocity` in points per
    /// second, `distance` what is left to travel: SwiftUI wants the speed as
    /// a share of the distance.
    static func thrown(velocity: CGFloat, distance: CGFloat) -> Animation {
        guard abs(distance) > 0.5 else { return glide }
        let share = max(-12, min(12, velocity / distance))
        return .interpolatingSpring(
            Spring(response: 0.34, dampingRatio: 0.86), initialVelocity: share
        )
    }

    /// Where a flick would come to rest: the iOS rule, decelerating at the
    /// scroll view's normal rate.
    static func project(_ velocity: CGFloat) -> CGFloat {
        let rate: CGFloat = 0.998
        return velocity / 1000 * rate / (1 - rate)
    }
}

/// The column beside the camera on a screen that has one at its side (the
/// iPhone Duo's outer screen, and its inner one held sideways): the tabs
/// screen's column lives there, by the hand, and the page runs the whole
/// width under it.
struct Rail: Equatable {
    var width: CGFloat = 0
    /// The column is on the left (the screen turned the other way).
    var leading = false

    var on: Bool { width > 40 }

    static func of(_ insets: EdgeInsets) -> Rail {
        if insets.trailing > 40 { return Rail(width: insets.trailing) }
        if insets.leading > 40 { return Rail(width: insets.leading, leading: true) }
        return Rail()
    }

    /// Where a round button sits across the column.
    var inset: CGFloat { (width - Metrics.pill) / 2 }
    var edge: Edge.Set { leading ? .leading : .trailing }
    var alignment: Alignment { leading ? .bottomLeading : .bottomTrailing }
    /// Outward, toward the column's edge.
    var out: CGFloat { leading ? -1 : 1 }
}

enum Metrics {
    /// The pill at rest, and folded while a page scrolls.
    static let pill: CGFloat = 48
    static let pillFolded: CGFloat = 30
    /// Room left at the foot of a page so its end can scroll clear of the pill.
    static let pillRoom: CGFloat = 64
    /// How much of the screen's foot the pill holds, the home bar included:
    /// what pages are told is covered, and how tall the blur under the pill
    /// is. One number for both, and it doesn't change when the pill folds, so
    /// a page's fixed button never moves while the page scrolls and never
    /// sits under the pill or the blur.
    static func foot(_ safeBottom: CGFloat) -> CGFloat { safeBottom + 8 + pill + 14 }
    /// The same, with the bar folded to Safari's small capsule.
    static func footFolded(_ safeBottom: CGFloat) -> CGFloat { safeBottom + pillFolded + 6 }

    /// Between two pages while they're being walked.
    static let gap: CGFloat = 12
}
