import StoreKitTest
import XCTest

/// Buys the subscription in Apple's local test store.
@MainActor
final class PurchaseTests: XCTestCase {
    func testSubscribingOpensTheApp() throws {
        continueAfterFailure = false
        let store = try SKTestSession(configurationFileNamed: "Dayflow")
        store.resetToDefaultState()
        store.disableDialogs = true
        store.clearTransactions()
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-screen", "today", "-purchase", "YES", "-look", "dark"]
        app.launch()
        let subscribe = app.buttons["subscribe"]
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["plan-day"].exists, "The app must stay closed until it is paid for")
        let offered = expectation(for: NSPredicate(format: "label CONTAINS %@", "7-day free trial"), evaluatedWith: subscribe)
        if XCTWaiter.wait(for: [offered], timeout: 30) != .completed {
            XCTFail("No trial offered. On screen: " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | ") + " | button: " + subscribe.label)
        }
        XCTAssertTrue(app.staticTexts["trial-terms"].label.contains("$4.00"), "The price after the trial must be shown")
        // The build copies this picture out; it is the only place the real offer shows.
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/dayflow-paywall.png"))
        subscribe.tap()
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 15))
        store.clearTransactions()
    }
}
