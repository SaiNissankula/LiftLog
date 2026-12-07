import XCTest

/// The standalone watch screens (#26, 0.4), driven like a person would: pick a routine, log sets
/// one at a time, walk back to fix one, rest, and finish from the workout list.
/// `-uiTest` gives the app an in-memory store with a "Pull A" routine (row, pulldown, curl,
/// 3 sets each) and last week's session at 135 × 8, and no iCloud, phone or HealthKit.
final class StandaloneWorkoutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTest"]
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func text(_ e: XCUIElement) -> String {
        guard e.exists else { return "nothing" }
        return [e.label, e.value as? String].compactMap { $0 }.joined(separator: " ")
    }

    private func waitFor(_ id: String, toContain t: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        let found = NSPredicate { [unowned self] _, _ in e.exists && text(e).contains(t) }
        let result = XCTWaiter().wait(for: [expectation(for: found, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "\(id) shows “\(t)”, got “\(text(e))”", file: file, line: line)
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        XCTAssertTrue(e.waitForExistence(timeout: 5), "\(id) is on screen", file: file, line: line)
        e.tap()
    }

    /// Back from the set screen to the workout list.
    private func backToList() {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
    }

    /// Home lists the routines with the next one first; tapping it opens set 1.
    func testStartLogFixRestFinish() {
        tap("routine-Pull A")

        // The set screen: first exercise, set 1 of 3, last week's numbers in big boxes.
        waitFor("exercise", toContain: "Row")
        waitFor("setLine", toContain: "Set 1 of 3")
        waitFor("previous", toContain: "135 × 8")
        waitFor("weight", toContain: "135")
        waitFor("setsDone", toContain: "0/9 sets")

        // The crown turns the outlined box: weight first, then reps after tapping it.
        tap("weight")
        XCUIDevice.shared.rotateDigitalCrown(delta: 1)
        let weightMoved = NSPredicate { [unowned self] _, _ in !text(element("weight")).contains("135") }
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: weightMoved, evaluatedWith: nil)], timeout: 5), .completed,
                       "the crown changes the weight")

        // Swipe up for this set's extras: RPE none → 6 → 6.5, and one more set.
        app.swipeUp()
        tap("rpe")
        waitFor("rpe", toContain: "RPE 6")
        tap("rpe")
        waitFor("rpe", toContain: "RPE 6.5")
        tap("addSet")   // back to the set, which is the new one up next
        waitFor("setLine", toContain: "of 4")
        waitFor("setsDone", toContain: "0/10 sets")

        // Tick: rest with the whole next set; skip it and set 2 is up.
        tap("tick")
        waitFor("restLabel", toContain: "REST")
        app.buttons["Skip"].firstMatch.tap()
        waitFor("setLine", toContain: "Set 2 of 4")
        waitFor("setsDone", toContain: "1/10 sets")

        // ‹ goes back to the logged set; ✓ there reopens it.
        tap("back")
        waitFor("setLine", toContain: "Set 1 of 4 · done")
        tap("tick")
        waitFor("setsDone", toContain: "0/10 sets")
        waitFor("setLine", toContain: "Set 1 of 4")

        // Log it again, then finish from the workout list with the inline second tap.
        tap("tick")
        waitFor("restLabel", toContain: "REST")
        app.buttons["Skip"].firstMatch.tap()
        backToList()
        waitFor("exercise-Barbell Row", toContain: "1/4 sets")
        app.swipeUp()
        let finish = app.buttons["Finish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        let again = app.buttons["Tap again to finish"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        again.tap()

        waitFor("summaryTitle", toContain: "Pull A done")
        waitFor("summaryLine", toContain: "1 sets")
        app.buttons["Done"].tap()
        XCTAssertTrue(element("routine-Pull A").waitForExistence(timeout: 5), "back to the routine list after Done")
    }

    /// The workout list shows every exercise; tapping one opens its next open set.
    func testWorkoutListOpensAnExercise() {
        tap("routine-Pull A")
        waitFor("setLine", toContain: "Set 1 of 3")
        backToList()
        tap("exercise-Lat Pulldown")
        waitFor("exercise", toContain: "Lat Pulldown")
        waitFor("setLine", toContain: "Set 1 of 3")
        // ‹ from the first set of an exercise reaches the last set of the one before.
        tap("back")
        waitFor("exercise", toContain: "Row")
        waitFor("setLine", toContain: "Set 3 of 3")
    }

    /// Start empty, add an exercise from the library, then discard with a second tap.
    func testEmptyWorkoutAndDiscard() {
        tap("Empty workout")
        XCTAssertTrue(app.staticTexts["No exercises yet"].waitForExistence(timeout: 5))
        app.buttons["Add exercise"].firstMatch.tap()
        let bench = app.buttons["Bench Press"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 5), "the library is on the watch")
        bench.tap()
        waitFor("exercise", toContain: "Bench Press")

        backToList()
        app.swipeUp()
        let discard = app.buttons["Discard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        let again = app.buttons["Tap again to discard"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        again.tap()
        XCTAssertTrue(element("routine-Pull A").waitForExistence(timeout: 5), "back to the routine list, nothing saved")
    }
}
