import XCTest

/// Uses the app the way a person does, on sample data.
final class TouchTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    private func open(_ screen: String) {
        app.launchArguments = ["-demo", screen]
        app.launch()
    }

    private func text(startingWith start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    func testSlidingToTheEndSaysComingSoon() {
        open("touch")
        let slider = app.buttons["Order snacks"]
        XCTAssertTrue(slider.waitForExistence(timeout: 20))
        func point(_ x: Double) -> XCUICoordinate { slider.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.52)) }

        point(0.17).press(forDuration: 0.1, thenDragTo: point(0.5))
        XCTAssertTrue(slider.waitForExistence(timeout: 3), "Letting go halfway should not order anything")
        XCTAssertFalse(app.buttons["Coming soon"].exists)

        point(0.17).press(forDuration: 0.1, thenDragTo: point(0.86))
        XCTAssertTrue(app.buttons["Coming soon"].waitForExistence(timeout: 6))
        XCTAssertTrue(slider.waitForExistence(timeout: 15), "The knob should go back afterwards")
    }

    func testMemberSendsASuggestion() {
        open("touch")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Suggestion'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()
        XCTAssertTrue(app.navigationBars["Suggestion"].waitForExistence(timeout: 8))
        // A field that grows with the text counts as a text view on some iOS versions.
        let box = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        box.tap()
        box.typeText("More sockets please")
        app.buttons["Send"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 12))
        XCTAssertTrue(app.navigationBars["Suggestion"].waitForNonExistence(timeout: 12), "The sheet closes once it is sent")
    }

    func testAdminSignsInWithEmailAndAddsAnHour() {
        open("login")
        let adminLink = app.buttons["Admin sign in"]
        XCTAssertTrue(adminLink.waitForExistence(timeout: 20))
        adminLink.tap()
        let email = app.textFields["Email"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("desk@example.com")
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("sample-pass\n")

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Demo Member'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        let addHour = app.buttons["Add 1h of study"]
        XCTAssertTrue(addHour.waitForExistence(timeout: 8))
        XCTAssertTrue(text(startingWith: "6h 2").exists)
        addHour.tap()
        XCTAssertTrue(text(startingWith: "7h 2").waitForExistence(timeout: 8))
    }

    func testAdminCreatesAMember() {
        open("admin")
        let plus = app.buttons["New member"]
        XCTAssertTrue(plus.waitForExistence(timeout: 20))
        plus.tap()
        for (field, value) in [("Name", "Touch Test"), ("Phone number", "944555666"), ("Password", "sample-pass")] {
            let box = app.textFields[field]
            XCTAssertTrue(box.waitForExistence(timeout: 8), field)
            box.tap()
            box.typeText(value)
        }
        app.buttons["Create account"].tap()
        XCTAssertTrue(app.buttons["Add 1h of gaming"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Touch Test"].exists)
    }
}
