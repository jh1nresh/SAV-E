import XCTest

final class SAVEOnboardingCarouselTests: SAVEUITestCase {
    @MainActor
    func testExampleKeepsOnePlaceAcrossThreeStates() {
        let app = launchOnboardingApp()
        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: launchTimeout))
        XCTAssertEqual(primary.label, "Start mapping")
        XCTAssertFalse(app.textViews["onboarding.clueEditor"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.wordSwap"].exists)
        assertActionVisible(primary, in: app)
        attach(app, name: "selected-a-en-source")
        primary.tap()
        XCTAssertTrue(app.descendants(matching: .any)["opening.loading"].waitForExistence(timeout: stepTimeout))
    }

    @MainActor
    func testTraditionalChineseExampleAndOptionalLanguage() {
        let app = launchOnboardingApp()
        XCTAssertTrue(app.buttons["onboarding.language"].waitForExistence(timeout: launchTimeout))
        app.buttons["onboarding.language"].tap()
        app.buttons["onboarding.language.zh-Hant"].tap()
        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: stepTimeout))
        XCTAssertEqual(primary.label, "開始收藏")
        assertActionVisible(primary, in: app)
        attach(app, name: "selected-a-zh-source")
        app.buttons["onboarding.skip"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["opening.loading"].waitForExistence(timeout: stepTimeout))
    }

    @MainActor
    func testRejectBackAndSkipDoNotRequireConfirmation() {
        let app = launchOnboardingApp()
        let skip = app.buttons["onboarding.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: launchTimeout))
        assertActionVisible(skip, in: app)
        skip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["opening.loading"].waitForExistence(timeout: stepTimeout))
    }

    @MainActor
    func testOwnClueBypassesFictionalResult() {
        let app = launchOnboardingApp()
        let own = app.buttons["onboarding.ownClue"]
        XCTAssertTrue(own.waitForExistence(timeout: launchTimeout))
        own.tap()
        let editor = app.textViews["onboarding.clueEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: stepTimeout))
        let next = app.buttons["onboarding.continueClue"]
        XCTAssertFalse(next.isEnabled)
        typeText("A quiet cafe in Taipei", into: editor)
        XCTAssertTrue(next.isEnabled)
        assertActionVisible(next, in: app)
        attach(app, name: "selected-a-own-clue")
        next.tap()
        XCTAssertTrue(app.descendants(matching: .any)["opening.loading"].waitForExistence(timeout: stepTimeout))
        XCTAssertFalse(app.staticTexts["Hidden Moon Cafe"].exists)
    }

    @MainActor
    func testLargeTypeKeepsPrimaryAndSkipReachable() {
        let app = launchOnboardingApp(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: launchTimeout))
        assertActionVisible(primary, in: app)
        assertActionVisible(app.buttons["onboarding.skip"], in: app)
        assertActionVisible(app.buttons["onboarding.ownClue"], in: app)
        attach(app, name: "selected-a-large-type")
        primary.tap()
        XCTAssertTrue(app.descendants(matching: .any)["opening.loading"].waitForExistence(timeout: stepTimeout))
    }

    @MainActor
    private func launchOnboardingApp(extra: [String] = []) -> XCUIApplication {
        let app = makeApp(launchArguments: [
            "--uitest-reset-onboarding", "--uitest-hold-opening",
            "-save.appLanguage", "en"
        ] + extra, launchEnvironment: ["SAVE_UI_TEST_STORAGE_ID": UUID().uuidString.lowercased()])
        launch(app)
        return app
    }

    @MainActor
    private func assertActionVisible(_ element: XCUIElement, in app: XCUIApplication,
                                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitUntilHittable(element), file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.height, 44, file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.minX, app.frame.minX, file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.minY, app.frame.minY, file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxX, app.frame.maxX, file: file, line: line)
        XCTAssertLessThanOrEqual(element.frame.maxY, app.frame.maxY, file: file, line: line)
    }
}
