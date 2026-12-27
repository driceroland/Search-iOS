import XCTest

/// A page's own full screen (tools/fullscreen/page.html): the whole screen
/// while it lasts, whichever way the phone is turned, and the page exactly
/// as it was once it's over.
final class FullScreenTests: XCTestCase {
    private var app: XCUIApplication!

    /// WebKit's full screen never tells XCTest it has come to rest, and
    /// XCTest then waits a minute before every tap: the waits here are for
    /// what the page says instead.
    override class func setUp() {
        let wait = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        guard let process = NSClassFromString("XCUIApplicationProcess"),
              let method = class_getInstanceMethod(process, wait) else { return }
        let pause: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in Thread.sleep(forTimeInterval: 0.3) }
        method_setImplementation(method, imp_implementationWithBlock(pause))
    }

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication(bundleIdentifier: "com.officecommun.search")
        app.launch()
        Thread.sleep(forTimeInterval: 2)
    }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func testTurnedInFullScreenPageThatFits() { turned("?fit") }
    func testTurnedInFullScreenPlainPage() { turned("") }
    func testSidewaysAlreadyPageThatFits() { sideways("?fit") }
    func testSidewaysAlreadyPlainPage() { sideways("") }

    private func turned(_ query: String) {
        let before = open(query)
        tap()
        fills(wide: false)
        XCUIDevice.shared.orientation = .landscapeLeft
        fills(wide: true)
        XCUIDevice.shared.orientation = .portrait
        fills(wide: false)
        XCUIDevice.shared.orientation = .landscapeRight
        fills(wide: true)
        tap()
        says(before)
    }

    private func sideways(_ query: String) {
        let before = open(query)
        XCUIDevice.shared.orientation = .landscapeLeft
        tap()
        fills(wide: true)
        tap()
        says(before)
    }

    /// The page, which scrolls itself a little: what it says of itself at rest.
    private func open(_ query: String) -> String {
        // A simulator just started can lose the first link it's given.
        var opened = false
        for _ in 0..<3 where !opened {
            app.open(URL(string: "http://127.0.0.1:8931/page.html\(query)")!)
            opened = line("page ").waitForExistence(timeout: 20)
        }
        XCTAssertTrue(opened, "the page never loaded")
        Thread.sleep(forTimeInterval: 2)
        return line("page ").label
    }

    private func tap() {
        Thread.sleep(forTimeInterval: 1.5)
        app.webViews.buttons["Full"].firstMatch.tap()
    }

    private func line(_ start: String) -> XCUIElement {
        app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func fills(wide: Bool, line at: UInt = #line) {
        let size = XCUIScreen.main.screenshot().image.size
        let short = Int(min(size.width, size.height).rounded()), long = Int(max(size.width, size.height).rounded())
        let (w, h) = wide ? (long, short) : (short, long)
        says("full \(w)x\(h) player 0,0,\(w),\(h) small \(h)", line: at)
    }

    private func says(_ text: String, line at: UInt = #line) {
        let there = app.webViews.staticTexts[text].firstMatch.waitForExistence(timeout: 12)
        let now = app.webViews.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("player") }
        XCTAssertTrue(there, "wanted \(text), got \(now)", line: at)
    }
}
