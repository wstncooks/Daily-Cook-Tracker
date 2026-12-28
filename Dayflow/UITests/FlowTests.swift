import XCTest

/// Drives the running app on made-up data, the way a person would.
@MainActor
final class FlowTests: XCTestCase {
    private func launch(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-screen", screen]
        app.launch()
        return app
    }
    private func add(_ text: String, _ app: XCUIApplication) {
        app.buttons["quick-add"].firstMatch.tap()
        let field = app.textFields["quick-add-text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        // The first-run keyboard tip covers the keys.
        if app.buttons["Continue"].waitForExistence(timeout: 1) { app.buttons["Continue"].tap() }
        field.typeText(text)
        app.buttons["quick-add-save"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }
    private func text(_ part: String, _ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testFinishingTheLastTaskCompletesTheDay() {
        let app = launch("complete")
        XCTAssertTrue(text("4 of 4 tasks done", app).waitForExistence(timeout: 10))
        add("Tape boxes today", app)
        XCTAssertTrue(text("4 of 5 tasks done", app).waitForExistence(timeout: 5))
        XCTAssertFalse(text("Day complete", app).exists)
        app.buttons["Mark done"].firstMatch.tap()
        XCTAssertTrue(text("Day complete", app).waitForExistence(timeout: 5))
        XCTAssertTrue(text("5 of 5 tasks done", app).exists)
    }

    func testTypedEventLandsOnItsDay() {
        let app = launch("week")
        add("Haircut today 3pm for 45m", app)
        XCTAssertTrue(text("Haircut", app).waitForExistence(timeout: 5))
    }

    func testDraggingATaskSchedulesIt() {
        let app = launch("today")
        let chip = app.descendants(matching: .any)["tray-Plan spring trip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        chip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)), withVelocity: 250, thenHoldForDuration: 0.8)
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5))
        XCTAssertTrue(text("Plan spring trip", app).exists)
    }

    func testSuggestedPlanIsAddedOnlyWhenAccepted() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["plan-day"].waitForExistence(timeout: 10))
        app.buttons["plan-day"].tap()
        XCTAssertTrue(app.buttons["accept-plan"].waitForExistence(timeout: 5))
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.buttons["accept-plan"].waitForNonExistence(timeout: 5))
        app.buttons["plan-day"].tap()
        app.buttons["accept-plan"].tap()
        XCTAssertTrue(text("to your calendar", app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["tray-Plan spring trip"].firstMatch.waitForNonExistence(timeout: 5))
    }

    func testSwitchingViews() {
        let app = launch("today")
        for name in ["3 Days", "Week", "Month", "Day"] {
            XCTAssertTrue(app.buttons["view-menu"].waitForExistence(timeout: 10))
            app.buttons["view-menu"].tap()
            XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5), name)
            app.buttons[name].tap()
        }
        XCTAssertTrue(text("tasks done", app).waitForExistence(timeout: 5))
    }

    func testAddingFromTheTaskList() {
        let app = launch("inbox")
        let field = app.textFields["task-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        if app.buttons["Continue"].waitForExistence(timeout: 1) { app.buttons["Continue"].tap() }
        field.typeText("Order tape tomorrow\n")
        XCTAssertTrue(text("Order tape", app).waitForExistence(timeout: 5))
    }

    func testEndingAFocusSessionEarnsPoints() {
        let app = launch("focus")
        XCTAssertTrue(app.buttons["End session"].waitForExistence(timeout: 10))
        app.buttons["End session"].tap()
        XCTAssertTrue(text("10m focused", app).waitForExistence(timeout: 5))
        XCTAssertTrue(text("+10 points", app).exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Mark “Plan spring trip”")).firstMatch.tap()
        // The finished task takes the demo past level 3.
        XCTAssertTrue(text("Level 4", app).waitForExistence(timeout: 5))
    }

    func testWritingANote() {
        let app = launch("inbox")
        let button = app.buttons["Add a note"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        let note = app.textViews["note-text"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        if app.buttons["Continue"].waitForExistence(timeout: 1) { app.buttons["Continue"].tap() }
        note.typeText("Ask for the 4x6 size")
        app.buttons["note-done"].tap()
        XCTAssertTrue(app.buttons["Note: Ask for the 4x6 size"].waitForExistence(timeout: 5))
    }

    func testSwitchingToTheWhiteBackground() {
        let app = launch("today")
        XCTAssertTrue(app.buttons["view-menu"].waitForExistence(timeout: 10))
        app.buttons["view-menu"].tap()
        XCTAssertTrue(app.buttons["White background"].waitForExistence(timeout: 5))
        app.buttons["White background"].tap()
        app.buttons["view-menu"].tap()
        XCTAssertTrue(app.buttons["Black background"].waitForExistence(timeout: 5))
    }

    func testLoggingAnExpense() {
        let app = launch("money")
        let total = app.staticTexts["month-total"]
        XCTAssertTrue(total.waitForExistence(timeout: 10))
        let before = total.label
        app.buttons["add-expense"].tap()
        let amount = app.textFields["expense-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("12.50")
        app.buttons["Travel"].firstMatch.tap()
        app.buttons["expense-save"].tap()
        XCTAssertTrue(text("12.50", app).waitForExistence(timeout: 5))
        XCTAssertNotEqual(total.label, before)
    }

    func testMonthShowsEveryDay() {
        let app = launch("month")
        let cal = Calendar.current, month = cal.dateInterval(of: .month, for: Date())!
        for offset in [0, 1, 6, 13, 27] {
            let day = cal.date(byAdding: .day, value: offset, to: month.start)!
            XCTAssertTrue(app.buttons[day.formatted(date: .complete, time: .omitted)].waitForExistence(timeout: 5), "Missing day \(offset + 1)")
        }
    }

    func testOneTapSchedule() {
        let app = launch("inbox")
        let schedule = app.buttons.matching(NSPredicate(format: "label == %@", "Schedule in the next open slot"))
        XCTAssertTrue(schedule.firstMatch.waitForExistence(timeout: 10))
        let before = schedule.count
        schedule.firstMatch.tap()
        XCTAssertTrue(text("Scheduled", app).waitForExistence(timeout: 5))
        XCTAssertEqual(schedule.count, before - 1)
    }
}
