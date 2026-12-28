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
        app.launchArguments = ["-demo", "YES", "-screen", "today", "-purchase", "YES"]
        app.launch()
        let subscribe = app.buttons["subscribe"]
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["plan-day"].exists, "The app must stay closed until it is paid for")
        let priced = expectation(for: NSPredicate(format: "label CONTAINS %@", "$4.00"), evaluatedWith: subscribe)
        wait(for: [priced], timeout: 15)
        subscribe.tap()
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 15))
        store.clearTransactions()
    }
}
