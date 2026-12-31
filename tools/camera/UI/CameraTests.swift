import XCTest

/// The row under a closed iPhone Duo's camera (tools/camera/page.html): it
/// ends short of it, and the page is otherwise left as the site made it.
final class CameraTests: XCTestCase {
    private static var app: XCUIApplication!

    override class func setUp() {
        // XCTest waits a minute for a web page to come to rest: the wait here
        // is for what the page says instead (as in tools/fullscreen).
        let wait = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        if let process = NSClassFromString("XCUIApplicationProcess"), let method = class_getInstanceMethod(process, wait) {
            let pause: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in Thread.sleep(forTimeInterval: 0.3) }
            method_setImplementation(method, imp_implementationWithBlock(pause))
        }
        app = XCUIApplication(bundleIdentifier: "com.officecommun.search")
        app.launch()
        Thread.sleep(forTimeInterval: 2)
    }

    func testRow() { page("row") }
    func testFirstDrawn() { page("first") }
    func testScrolled() { page("scroll") }
    func testSiteChangesIt() { page("site") }
    func testSiteInsists() { page("important") }
    func testButtonsColour() { page("colour") }
    func testLateButtons() { page("late") }
    func testNoRoom() { page("push") }
    func testLongWords() { page("words") }
    func testListScrolledPast() { page("list") }
    func testWholeHeader() { page("whole") }
    func testRowsOfTheirOwn() { page("bands") }
    func testHeaderGrows() { page("grow") }
    func testLine() { page("line") }
    func testBarThatSticks() { page("stick") }
    func testSearchField() { page("field") }
    func testStrip() { page("strip") }

    private func page(_ name: String) {
        let said = Self.app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name + " ")).firstMatch
        // A simulator just started can lose the first link it's given.
        for _ in 0..<3 where !said.exists {
            Self.app.open(URL(string: "http://127.0.0.1:8931/page.html?\(name)")!)
            _ = said.waitForExistence(timeout: 20)
        }
        XCTAssertEqual(said.exists ? said.label : "the page never loaded", name + " ok")
    }
}
