#if TIPSTROKE_FLUTTER_HOST
import XCTest
import UIKit

final class FlutterGalleryTests: XCTestCase {
    func testDrawSaveAndReopenThroughNativeGallery() throws {
        let app = XCUIApplication()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).firstMatch
        }
        func openSharedGallery() throws {
            app.launch()
            let launch = app.buttons["Open Flutter editor"]
            XCTAssertTrue(launch.waitForExistence(timeout: 20), app.debugDescription)
            launch.tap()
            XCTAssertTrue(item("New drawing").waitForExistence(timeout: 20), app.debugDescription)
        }
        try openSharedGallery()
        item("New drawing").tap()
        let create = item("Create")
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let pen = item("Pen")
        XCTAssertTrue(pen.waitForExistence(timeout: 15), app.debugDescription)
        pen.tap()
        let clean = try countDarkCenterPixels(app.screenshot())
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.49))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.49))
        start.press(forDuration: 0.12, thenDragTo: end)
        let undo = item("Undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertTrue(undo.isEnabled)
        let painted = app.screenshot()
        let ink = try countDarkCenterPixels(painted)
        XCTAssertGreaterThan(ink - clean, 100)
        keep(painted, "Stroke before relaunch")
        item("Back").tap()
        XCTAssertTrue(item("New drawing").waitForExistence(timeout: 12))
        item("Back to TipStroke").tap()
        XCTAssertTrue(app.buttons["Open Flutter editor"].waitForExistence(timeout: 10))
        app.terminate()

        try openSharedGallery()
        let project = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Untitled")).firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 8), app.debugDescription)
        project.tap()
        XCTAssertTrue(pen.waitForExistence(timeout: 10), app.debugDescription)
        pen.tap()
        let reopened = app.screenshot()
        // Same pen and viewport; the center lies inside blank white paper until the stroke is drawn.
        XCTAssertLessThanOrEqual(abs(try countDarkCenterPixels(reopened) - ink), max(20, (ink - clean) / 20))
        keep(reopened, "Reopened Flutter drawing")
    }

    private func countDarkCenterPixels(_ source: XCUIScreenshot) throws -> Int {
        let image = try XCTUnwrap(source.image.cgImage)
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let area = CGRect(x: width * 0.4, y: height * 0.45, width: width * 0.2, height: height * 0.08).integral
        let cropped = try XCTUnwrap(image.cropping(to: area))
        var samples = [UInt8](repeating: 0, count: cropped.width * cropped.height)
        try samples.withUnsafeMutableBytes { bytes in
            let bitmap = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: cropped.width, height: cropped.height,
                bitsPerComponent: 8, bytesPerRow: cropped.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
            bitmap.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        }
        return samples.filter { $0 < 120 }.count
    }

    private func keep(_ image: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
