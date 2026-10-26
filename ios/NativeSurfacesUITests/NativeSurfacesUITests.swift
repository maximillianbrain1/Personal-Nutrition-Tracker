import XCTest

/// Requires the simulator-only native integration fixture to have published its
/// Live Activity first. This target never runs against a physical device.
final class NativeSurfacesUITests: XCTestCase {
    @MainActor
    func testNativeActivityPresentation() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Native QA uses synthetic simulator-only state")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Notification Center renders the same ActivityConfiguration as the
        // Lock Screen while keeping the test independent of device passcodes.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.01))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.8)))
        XCTAssertTrue(springboard.staticTexts["Simulator QA workout"].waitForExistence(timeout: 15), "Live Activity should be visible in Notification Center")
        let always = springboard.buttons["Always Allow"]
        let allow = springboard.buttons["Allow"]
        if always.waitForExistence(timeout: 2) { always.tap() }
        else if allow.exists { allow.tap() }
        XCTAssertTrue(springboard.buttons["Skip rest"].exists)
        let attachment = XCTAttachment(screenshot: springboard.screenshot())
        attachment.name = "native-notification-center"
        attachment.lifetime = .keepAlways
        add(attachment)
        let hierarchy = XCTAttachment(string: springboard.debugDescription)
        hierarchy.name = "native-activity-accessibility"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        XCUIDevice.shared.press(.home)
        #endif
    }
    @MainActor
    func testWidgetGalleryAndHomeScreen() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Native QA uses synthetic simulator-only state")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // This dedicated QA simulator has the fixture app on its final Home
        // page. Home icon AX nodes can have zero frames; navigate from the
        // observable App Library and use the verified icon position instead.
        for _ in 0..<4 {
            if springboard.searchFields["App Library"].isHittable { break }
            springboard.swipeLeft()
        }
        springboard.swipeRight()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.24)).press(forDuration: 1.5)
        let editHome = springboard.descendants(matching: .any).matching(identifier: "Edit Home Screen").firstMatch
        XCTAssertTrue(editHome.waitForExistence(timeout: 10))
        editHome.tap()
        let edit = springboard.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let addControl = springboard.descendants(matching: .any).matching(identifier: "Add Widget").firstMatch
        XCTAssertTrue(addControl.waitForExistence(timeout: 10))
        addControl.tap()
        let search = springboard.searchFields["Search Widgets"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("ONT")
        let app = springboard.staticTexts["ONT Develop"].firstMatch
        XCTAssertTrue(app.waitForExistence(timeout: 10))
        app.tap()
        XCTAssertTrue(springboard.staticTexts["Calories & macros"].waitForExistence(timeout: 15))
        let gallery = XCTAttachment(screenshot: springboard.screenshot())
        gallery.name = "native-widget-gallery"
        gallery.lifetime = .keepAlways
        add(gallery)
        let hierarchy = XCTAttachment(string: springboard.debugDescription)
        hierarchy.name = "native-widget-gallery-accessibility"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        // Widget gallery's system Add control is rendered outside its remote
        // AX subtree on this simulator. Its observed bottom-center position is
        // stable on the dedicated iPhone 15 Pro Max QA device.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)).tap()
        XCUIDevice.shared.press(.home)
        // Home widget remote content is not exposed in SpringBoard AX on
        // iOS 18.6. Retain the actual screen for visual value/layout review.
        let home = XCTAttachment(screenshot: springboard.screenshot())
        home.name = "native-widget-home"
        home.lifetime = .keepAlways
        add(home)
        #endif
    }

}
