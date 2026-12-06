import SwiftUI

/// A tap you can feel. The difference between an interface that responds and
/// one that answers.
enum Feel {
    static func tick() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func nudge() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func done() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Something let go has come to rest: the tabs up, the page back, the
    /// next tab in place. Soft, felt as the end of the move.
    static func land() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.8)
    }

    /// A drag has passed the point where letting go finishes the move.
    static func cross() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func refuse() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// An almost-closed ring, turning. Turned by Core Animation: a SwiftUI
/// animation that repeats forever redraws on the main thread every frame
/// (the Mac measured it at 18 % of a core for the field's breath).
struct Ring: UIViewRepresentable {
    var size: CGFloat = 12

    func makeUIView(context: Context) -> RingView { RingView(size: size) }
    func updateUIView(_ view: RingView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RingView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class RingView: UIView {
    private let ring = CAShapeLayer()
    private let size: CGFloat

    init(size: CGFloat) {
        self.size = size
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        ring.fillColor = nil
        ring.lineWidth = 1.6
        ring.lineCap = .round
        ring.strokeEnd = 0.78
        layer.addSublayer(ring)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = bounds
        ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 0.8, dy: 0.8)).cgPath
        ring.strokeColor = UIColor(Palette.muted).resolvedColor(with: traitCollection)
            .withAlphaComponent(0.7).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, ring.animation(forKey: "turn") == nil else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = Double.pi * 2
        turn.duration = 0.85
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        ring.add(turn, forKey: "turn")
    }
}

/// The Mac's slow breath under the field on an empty tab: a soft shadow that
/// swells and settles, 2.6 s each way. Core Animation, for the same reason
/// as the ring.
struct Breath: UIViewRepresentable {
    var radius: CGFloat = 18

    func makeUIView(context: Context) -> BreathView { BreathView(radius: radius) }
    func updateUIView(_ view: BreathView, context: Context) {}
}

final class BreathView: UIView {
    private let glow = CALayer()
    private let radius: CGFloat

    init(radius: CGFloat) {
        self.radius = radius
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        glow.shadowRadius = 26
        glow.shadowOffset = .zero
        glow.shadowOpacity = 0.07
        layer.addSublayer(glow)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        glow.frame = bounds
        glow.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        glow.shadowColor = UIColor(Palette.ink).resolvedColor(with: traitCollection).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, glow.animation(forKey: "breath") == nil,
              !UIAccessibility.isReduceMotionEnabled
        else { return }
        let swell = CABasicAnimation(keyPath: "transform.scale")
        swell.fromValue = 0.97
        swell.toValue = 1.03
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.65
        fade.toValue = 1
        let breath = CAAnimationGroup()
        breath.animations = [swell, fade]
        breath.duration = 2.6
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        glow.add(breath, forKey: "breath")
    }
}

/// Wrong address, said without a dialog: the field shivers and stops.
struct Shake: GeometryEffect {
    var travel: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let decay = 1 - travel
        return ProjectionTransform(
            CGAffineTransform(translationX: sin(travel * .pi * 6) * 7 * decay, y: 0)
        )
    }
}

// MARK: - gestures

// UIKit's recognizers, for what SwiftUI's gestures can't say: a pan that knows
// its speed and its axis, a tap that gives way to it, and a hold that gives way
// to both.

struct Pan: UIGestureRecognizerRepresentable {
    var begins: (CGPoint) -> Bool = { _ in true }
    let action: (UIPanGestureRecognizer) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(begins: begins) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.begins = begins
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        action(recognizer)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var begins: (CGPoint) -> Bool
        init(begins: @escaping (CGPoint) -> Bool) { self.begins = begins }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            return begins(pan.velocity(in: pan.view))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// A pan that starts only when the finger sets off sideways, and lets the
/// scroll view under it have every other drag. SwiftUI's DragGesture on a
/// line inside a ScrollView keeps the scroll from starting at all (iOS 18).
struct SidePan: UIGestureRecognizerRepresentable {
    /// Which way it may set off, from the finger's first speed; sideways
    /// either way unless told otherwise.
    var begins: (CGPoint) -> Bool = { abs($0.x) > abs($0.y) * 1.2 }
    let action: (UIPanGestureRecognizer) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Guard { Guard(begins: begins) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        action(recognizer)
    }

    final class Guard: NSObject, UIGestureRecognizerDelegate {
        let begins: (CGPoint) -> Bool
        init(begins: @escaping (CGPoint) -> Bool) { self.begins = begins }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            return begins(pan.velocity(in: pan.view))
        }
    }
}

struct Tap: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { action() }
    }
}

struct Hold: UIGestureRecognizerRepresentable {
    /// Off, it lets the hold through to a hold further out.
    var enabled = true
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = 0.35
        hold.isEnabled = enabled
        return hold
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.state == .began { action() }
    }
}

// MARK: - the keyboard

/// Where the keyboard is, moved the way the keyboard moves. The field rides on
/// it and the pill turns into the field and back on the same curve and in the
/// same time, so the two travel as one thing instead of the field snapping
/// while the keyboard is still on its way.
@MainActor
final class Keyboard: ObservableObject {
    /// How far the keyboard reaches up from the bottom of the screen.
    @Published private(set) var height: CGFloat = 0
    /// How long the keyboard's last move took; the next one is the same.
    private(set) var duration: Double = 0.25

    private var watching: [NSObjectProtocol] = []

    /// The keyboard's place is kept although the keyboard has gone: a tile
    /// on New tab is held, its menu took the keyboard away, and the page
    /// under it mustn't drop with it (the tile would leave the finger, and
    /// jump back up once the menu goes). Kept until the field is put away.
    static var held = false
    /// The field is up (Browser.editing): the keyboard going while it is can
    /// only be something over it taking the keyboard for a moment, a tile's
    /// menu. (Asked from inside the menu, as before, it never came in time:
    /// SwiftUI builds a menu's items with the view, not as it opens.)
    static var fieldUp = false
    /// The keyboard is up now.
    private(set) static var shown = false
    static let release = Notification.Name("Keyboard.release")

    init() {
        let center = NotificationCenter.default
        // The did- notices too: a keyboard from another app (a Chinese 10-key
        // one, say) can say its full height only once it's up, its word bar
        // included, and the pill was left under that bar.
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification,
                     UIResponder.keyboardWillChangeFrameNotification,
                     UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification] {
            watching.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                let end = (info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
                let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
                let hiding = note.name == UIResponder.keyboardWillHideNotification
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let reach: CGFloat
                    if hiding || end.isEmpty {
                        reach = 0
                    } else if let window = Keyboard.window() {
                        let local = window.screen.coordinateSpace.convert(end, to: window)
                        reach = max(0, window.bounds.maxY - local.minY)
                    } else {
                        reach = 0
                    }
                    if duration > 0 { self.duration = duration }
                    Keyboard.shown = reach > 0
                    if reach == 0, Keyboard.fieldUp, self.height > 0 { Keyboard.held = true }
                    // Kept only while something still has the typing: a tile's
                    // menu takes the keyboard but leaves the field first
                    // responder. The keyboard put away by its own key takes the
                    // typing with it (a moment after its will-hide notice, so
                    // the did- notices settle it), and the field comes down with
                    // it (#23: it stayed up until tapped).
                    if reach == 0, Keyboard.held {
                        if Keyboard.typing() {
                            // Asked again once the resign is through, so the
                            // field leaves with the keyboard, not after it.
                            DispatchQueue.main.async { [weak self] in
                                guard let self, Keyboard.held, !Keyboard.typing() else { return }
                                Keyboard.held = false
                                withAnimation(Keyboard.curve(self.duration)) { self.height = 0 }
                            }
                            return
                        }
                        Keyboard.held = false
                    }
                    guard reach != self.height else { return }
                    withAnimation(Keyboard.curve(self.duration)) { self.height = reach }
                }
            })
        }
        watching.append(center.addObserver(forName: Keyboard.release, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Keyboard.held else { return }
                Keyboard.held = false
                withAnimation(Keyboard.curve(self.duration)) { self.height = 0 }
            }
        })
    }

    /// Empties the text field that has the caret, through the field itself,
    /// so the keyboard stays and whoever watches it hears of it.
    static func emptyField() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if let field = window.firstResponderField() {
                    field.text = ""
                    field.sendActions(for: .editingChanged)
                    NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: field)
                    return
                }
            }
        }
    }

    /// The window that holds the keyboard: the first responder's own if there
    /// is one, else the foreground key window.
    private static func window() -> UIWindow? {
        if let view = Responder.current() as? UIView, let win = view.window { return win }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return active?.windows.first(where: \.isKeyWindow) ?? active?.windows.first
    }

    /// Whether a text field or text view in the app is first responder now.
    static func typing() -> Bool {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.firstResponderTextInput() { return true }
        }
        return false
    }

    /// The keyboard's own curve (UIKit's private curve 7), as SwiftUI can
    /// say it.
    static func curve(_ duration: Double) -> Animation {
        .timingCurve(0.380, 0.700, 0.125, 1.000, duration: max(0.2, duration))
    }

    var curve: Animation { Keyboard.curve(duration) }
}


private extension UIView {
    /// The text field inside this view that has the caret.
    func firstResponderField() -> UITextField? {
        if isFirstResponder, let field = self as? UITextField { return field }
        for view in subviews { if let found = view.firstResponderField() { return found } }
        return nil
    }

    /// This view or one inside it is a text input that is first responder.
    func firstResponderTextInput() -> Bool {
        if isFirstResponder, self is UITextInput { return true }
        return subviews.contains { $0.firstResponderTextInput() }
    }
}
