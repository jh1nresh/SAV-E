import XCTest

final class GalleryUITests: XCTestCase {
    @MainActor
    func testNightGalleryDetailAndSearch() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertFalse(app.buttons["gallery.bulb"].exists)
        let first = app.buttons["live.library.place.00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        let close = app.buttons["preview.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        capture("gallery-place-photo")
        close.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        let search = app.textFields["preview.search"]
        search.tap()
        search.typeText("xyz-no-match")
        XCTAssertTrue(app.staticTexts["preview.empty"].waitForExistence(timeout: 3))
        XCTAssertFalse(first.exists)
    }

    @MainActor
    func testLargeTextKeepsPlaceAndLightActionsReachable() {
        let app = XCUIApplication()
        app.launchArguments = ["--large-text"]
        app.launch()
        let first = app.buttons["live.library.place.00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(first.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["gallery.torch"].firstMatch.isHittable)
        capture("gallery-large-text")
        first.tap()
        XCTAssertTrue(app.buttons["preview.close"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func capture(_ name: String) {
        // Wait for the specified 250–440 ms scene/cord transition before visual evidence.
        Thread.sleep(forTimeInterval: 0.6)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReleasingTorchKeepsPhotoLit() {
        let app = XCUIApplication()
        app.launch()
        let torch = app.descendants(matching: .any).matching(identifier: "gallery.torch").firstMatch
        let first = app.buttons["live.library.place.00000000-0000-0000-0000-000000000001"]
        torch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)),
                   withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(first.exists)
        XCTAssertFalse(app.buttons["preview.close"].exists)
        XCTAssertEqual(first.value as? String, "Illuminated")
        capture("gallery-torch-released")
    }
}
