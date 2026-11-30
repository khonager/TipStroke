#if TIPSTROKE_FLUTTER_HOST
import XCTest

final class FlutterGalleryTests: XCTestCase {
    func testDrawSaveAndReopenThroughNativeGallery() throws {
        let app = XCUIApplication()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).firstMatch
        }
        func openSharedGallery() {
            app.launch()
            let launch = app.buttons["Open Flutter editor"]
            XCTAssertTrue(launch.waitForExistence(timeout: 20), app.debugDescription)
            launch.tap()
        }
        openSharedGallery()
        if item("New drawing").waitForExistence(timeout: 7) {
            item("New drawing").tap()
            let create = item("Create")
            XCTAssertTrue(create.waitForExistence(timeout: 8))
            create.tap()
        }
        let pen = item("Pen")
        XCTAssertTrue(pen.waitForExistence(timeout: 20), app.debugDescription)
        pen.tap()
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.49))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.49))
        start.press(forDuration: 0.12, thenDragTo: end)
        let undo = item("Undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertTrue(undo.isEnabled)
        let check = XCTAttachment(screenshot: app.screenshot())
        check.name = "Stroke before relaunch"
        check.lifetime = .keepAlways
        add(check)
        app.terminate()
        openSharedGallery()
        if item("Untitled").waitForExistence(timeout: 7) { item("Untitled").tap() }
        XCTAssertTrue(item("Pen").waitForExistence(timeout: 20), app.debugDescription)
        let reopened = XCTAttachment(screenshot: app.screenshot())
        reopened.name = "Reopened Flutter drawing"
        reopened.lifetime = .keepAlways
        add(reopened)
    }
}
#endif
