import XCTest

/// The standalone watch screens (#26), driven like a person would: start, log, rest, finish.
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

    private func label(_ id: String) -> String {
        let e = element(id)
        XCTAssertTrue(e.waitForExistence(timeout: 5), "\(id) is on screen")
        return e.label
    }

    private func waitFor(_ id: String, toContain text: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        let found = NSPredicate { _, _ in e.exists && e.label.contains(text) }
        let exp = expectation(for: found, evaluatedWith: nil)
        let result = XCTWaiter().wait(for: [exp], timeout: 5)
        XCTAssertEqual(result, .completed, "\(id) shows “\(text)”, got “\(e.exists ? e.label : "nothing")”", file: file, line: line)
    }

    /// Start the routine up next, change the set, log it, rest, then finish with the summary.
    func testStartLogRestFinish() {
        XCTAssertTrue(app.staticTexts["Pull A"].waitForExistence(timeout: 10), "idle shows the routine up next")
        app.buttons["Start"].tap()

        // The set screen: first exercise, set 1 of 3, last week's numbers copied in.
        waitFor("exercise", toContain: "Row")
        waitFor("setLine", toContain: "Set 1 of 3")
        waitFor("setLine", toContain: "last 135 × 8")
        XCTAssertEqual(label("weight"), "135")
        waitFor("setsDone", toContain: "0/9 sets")

        // Weight up a step, and the crown turns it too.
        element("weightUp").tap()
        XCTAssertNotEqual(label("weight"), "135", "the up arrow adds weight")
        let afterTap = label("weight")
        element("exercise").tap()   // focus the set, as a touch on the screen does
        XCUIDevice.shared.rotateDigitalCrown(delta: 1)
        let crownChanged = NSPredicate { [unowned self] _, _ in element("weight").label != afterTap }
        let crown = XCTWaiter().wait(for: [expectation(for: crownChanged, evaluatedWith: nil)], timeout: 5)
        XCTAssertEqual(crown, .completed, "the crown changes the weight")

        // RPE steps from none to 6 to 6.5.
        element("rpe").tap()
        waitFor("rpe", toContain: "RPE 6")
        element("rpe").tap()
        waitFor("rpe", toContain: "RPE 6.5")

        // One more set on this exercise.
        element("addSet").tap()
        waitFor("setLine", toContain: "of 4")
        waitFor("setsDone", toContain: "0/10 sets")

        // Tick: rest starts; skip it and the next set is up.
        element("tick").tap()
        waitFor("restLabel", toContain: "REST")
        app.buttons["Skip"].tap()
        waitFor("setLine", toContain: "Set 2 of 4")
        waitFor("setsDone", toContain: "1/10 sets")

        // Swipe up to finish; it needs a second tap, inline.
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
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5), "back to idle after Done")
    }

    /// Pick from the routine list, start empty, add an exercise, then discard with a second tap.
    func testRoutinePickerEmptyWorkoutAndDiscard() {
        let other = app.buttons["Other routine"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 10))
        other.tap()
        XCTAssertTrue(app.buttons["Pull A"].waitForExistence(timeout: 5), "the picker lists routines")
        app.buttons["Empty workout"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["No exercises yet"].waitForExistence(timeout: 5))
        app.buttons["Add exercise"].firstMatch.tap()
        let bench = app.buttons["Bench Press"].firstMatch
        XCTAssertTrue(bench.waitForExistence(timeout: 5), "the library is on the watch")
        bench.tap()
        waitFor("exercise", toContain: "Bench Press")

        app.swipeUp()
        let discard = app.buttons["Discard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        let again = app.buttons["Tap again to discard"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        again.tap()
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5), "back to idle, nothing saved")
    }

    /// Picking a routine from the list starts it.
    func testPickedRoutineStarts() {
        let other = app.buttons["Other routine"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 10))
        other.tap()
        let pull = app.buttons["Pull A"].firstMatch
        XCTAssertTrue(pull.waitForExistence(timeout: 5))
        pull.tap()
        waitFor("setLine", toContain: "Set 1 of 3")
    }
}
