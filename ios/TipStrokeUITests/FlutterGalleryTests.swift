#if TIPSTROKE_FLUTTER_HOST
import XCTest
import LocalAuthentication
import UIKit

final class FlutterGalleryTests: XCTestCase {
    func testDrawSaveAndReopenThroughFlutterGallery() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).firstMatch
        }
        func openSharedGallery() throws {
            app.launch()
            XCTAssertTrue(item("Gallery options").waitForExistence(timeout: 25), app.debugDescription)
            XCTAssertTrue(item("New drawing").waitForExistence(timeout: 8), app.debugDescription)
        }
        func canvasScreenshot(matching accepts: @escaping (Int) -> Bool) throws -> XCUIScreenshot {
            var matched: XCUIScreenshot?
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let image = app.screenshot()
                guard let count = try? self.countDarkCenterPixels(image), accepts(count) else { return false }
                matched = image
                return true
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, app.debugDescription)
            return try XCTUnwrap(matched)
        }
        try openSharedGallery()
        func checkGalleryRotation(_ orientation: UIDeviceOrientation) {
            XCUIDevice.shared.orientation = orientation
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let frame = app.frame
                return (frame.width > frame.height) == orientation.isLandscape
                    && item("Gallery options").isHittable && item("New drawing").isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
        }
        checkGalleryRotation(.landscapeLeft)
        checkGalleryRotation(.portrait)
        item("New drawing").tap()
        let create = item("Create")
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        XCTAssertTrue(item("Choose your paper").exists, app.debugDescription)
        XCTAssertTrue(item("From image").isHittable, app.debugDescription)
        keep(app.screenshot(), "Stacked paper canvas sizes")
        create.tap()
        let pen = item("editor-current-tip")
        XCTAssertTrue(pen.waitForExistence(timeout: 15), app.debugDescription)
        // The controls can become accessible before the first paper frame.
        let clean = try countDarkCenterPixels(canvasScreenshot { $0 == 0 })
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.49))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.68, dy: 0.49))
        start.press(forDuration: 0.12, thenDragTo: end)
        let undo = item("Undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertTrue(undo.isEnabled)
        let painted = try canvasScreenshot { $0 > clean + 100 }
        let ink = try countDarkCenterPixels(painted)
        XCTAssertGreaterThan(ink - clean, 100)
        keep(painted, "Stroke before relaunch")
        let back = item("Back"), export = item("editor-export"), redo = item("Redo")
        XCTAssertTrue(export.isHittable)
        XCTAssertTrue(redo.exists)
        XCTAssertLessThan(abs(back.frame.midX - export.frame.midX), abs(back.frame.midX - undo.frame.midX))
        XCTAssertLessThan(abs(redo.frame.midX - undo.frame.midX), abs(export.frame.midX - undo.frame.midX))
        let layers = item("editor-layers")
        XCTAssertTrue(layers.isHittable, app.debugDescription)
        layers.tap()
        let closeLayers = item("Close layers")
        XCTAssertTrue(closeLayers.waitForExistence(timeout: 5), app.debugDescription)
        keep(app.screenshot(), "Layers over the drawing")
        closeLayers.tap()
        item("Back").tap()
        XCTAssertTrue(item("New drawing").waitForExistence(timeout: 12))
        app.terminate()

        try openSharedGallery()
        let project = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Untitled")).firstMatch
        XCTAssertTrue(project.waitForExistence(timeout: 8), app.debugDescription)
        project.tap()
        XCTAssertTrue(pen.waitForExistence(timeout: 10), app.debugDescription)
        let reopened = try canvasScreenshot { abs($0 - ink) <= max(20, (ink - clean) / 20) }
        // Same pen and viewport; the center lies inside blank white paper until the stroke is drawn.
        XCTAssertLessThanOrEqual(abs(try countDarkCenterPixels(reopened) - ink), max(20, (ink - clean) / 20))
        keep(reopened, "Reopened Flutter drawing")

        if app.frame.width < 600 {
            let editorFrame = app.frame
            let centerInk = try countDarkCenterPixels(reopened)
            let more = item("Canvas actions")
            let backFrame = back.frame, moreFrame = more.frame, penFrame = pen.frame
            // The editor follows system orientation until the artist locks it.
            more.tap()
            let lock = item("Lock screen rotation")
            XCTAssertTrue(item("Canvas and layers").waitForExistence(timeout: 8), app.debugDescription)
            if !lock.exists || !lock.isHittable {
                item("Gestures and pen").swipeUp()
            }
            XCTAssertTrue(lock.waitForExistence(timeout: 8), app.debugDescription)
            lock.tap()
            XCTAssertTrue(lock.waitForNonExistence(timeout: 8), app.debugDescription)
            for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
                XCUIDevice.shared.orientation = orientation
                _ = try canvasScreenshot { abs($0 - centerInk) < 20 }
                XCTAssertEqual(app.frame.size, editorFrame.size)
                XCTAssertEqual(back.frame, backFrame)
                XCTAssertEqual(more.frame, moreFrame)
                XCTAssertEqual(pen.frame, penFrame)
            }
            back.tap()
            XCTAssertTrue(item("Gallery options").waitForExistence(timeout: 10), app.debugDescription)
            checkGalleryRotation(.landscapeLeft)
            checkGalleryRotation(.portrait)
            project.tap()
            XCTAssertTrue(pen.waitForExistence(timeout: 10), app.debugDescription)
            _ = try canvasScreenshot { abs($0 - centerInk) < 20 }
        }

        export.tap()
        item("Export editable project").tap()
        let proceed = item("Continue")
        XCTAssertTrue(proceed.waitForExistence(timeout: 10), app.debugDescription)
        proceed.tap()
        let filesSave = app.buttons["Save"].firstMatch
        // Files runs out of process. Its first accessibility snapshot alone
        // can take 30 seconds on a cold hosted simulator.
        XCTAssertTrue(filesSave.waitForExistence(timeout: 90), app.debugDescription)
        if !filesSave.isEnabled {
            let location = item(app.frame.width < 600 ? "On My iPhone" : "On My iPad")
            if location.exists && location.isHittable { location.tap() }
        }
        let canSave = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            filesSave.exists && filesSave.isEnabled && filesSave.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [canSave], timeout: 10), .completed, app.debugDescription)
        keep(app.screenshot(), "Editable project in Files")
        filesSave.tap()
        // A remote Files picker can dismiss before Flutter rebuilds its
        // accessibility tree. Wait for dismissal, then use a fresh button query.
        XCTAssertTrue(filesSave.waitForNonExistence(timeout: 90), app.debugDescription)
        let canvasActions = app.buttons["Canvas actions"]
        let actionsReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            canvasActions.exists && canvasActions.isEnabled && canvasActions.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [actionsReady], timeout: 30), .completed, app.debugDescription)
        canvasActions.tap()
        item("Animation timeline").tap()
        item("Expand timeline").tap()
        item("Add blank frame").tap()
        item("Collapse timeline").tap()
        export.tap()
        item("Export animation").tap()
        item("Share").tap()
        let sheet = item("ActivityListView")
        let remote = item("ShareSheet.RemoteContainerView")
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            sheet.exists || remote.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [presented], timeout: 30), .completed, app.debugDescription)
        keep(app.screenshot(), "System GIF share sheet")
        func sheetClosed(within seconds: TimeInterval) -> Bool {
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                !sheet.exists && !remote.exists
            }, object: nil)
            return XCTWaiter.wait(for: [closed], timeout: seconds) == .completed
        }
        // A remote Copy cell can fail the test just by querying isHittable.
        // Use its on-screen bounds when available, otherwise dismiss the sheet.
        let window = app.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let copy = item("Copy")
        let visibleCopy = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard copy.exists else { return false }
            let bounds = copy.frame
            return !bounds.isEmpty && window.contains(bounds)
        }, object: nil)
        if XCTWaiter.wait(for: [visibleCopy], timeout: 6) == .completed {
            let bounds = copy.frame
            origin.withOffset(CGVector(dx: bounds.midX - window.minX, dy: bounds.midY - window.minY)).tap()
        } else {
            // Compact sheets leave a tappable backdrop above their top edge.
            let frame = sheet.exists ? sheet.frame : remote.frame
            if frame.minY > window.minY + 30 && frame.minY < window.maxY {
                origin.withOffset(CGVector(dx: window.width / 2, dy: (frame.minY - window.minY) / 2)).tap()
            }
        }
        if !sheetClosed(within: 3) {
            // The remote container can span the whole screen. Start inside
            // the sheet, clear of the system gestures at the status bar.
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(sheetClosed(within: 15), app.debugDescription)
        // Some activities complete the export while dismissing their sheet.
        if !item("Export animation").exists && export.isHittable {
            export.tap()
            item("Export animation").tap()
        }
        let save = item("Save")
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in save.exists && save.isEnabled && save.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
        save.tap()
        let photos = item("Photos")
        XCTAssertTrue(photos.waitForExistence(timeout: 6))
        photos.tap()
        let permissions = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        // A busy simulator can surface Photos permission after encoding finishes.
        // Keep watching for the decision until the export dialog actually closes.
        let deadline = Date().addingTimeInterval(100)
        while item("Export animation").exists && Date() < deadline {
            if permissions.exists {
                let allow = permissions.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Allow' OR label BEGINSWITH[c] 'Add'")).firstMatch
                if allow.exists && allow.isHittable { allow.tap() }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertFalse(item("Export animation").exists, app.debugDescription)
        item("Undo").tap()
        item("Canvas actions").tap()
        item("Animation timeline").tap()

        item("Back").tap()
        XCTAssertTrue(item("Import").waitForExistence(timeout: 12), app.debugDescription)
        item("New drawing").tap()
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        // A pushed Flutter screen can paint before XCTest refreshes its
        // accessibility snapshot on iPad. Verify the canvas receives input.
        XCTAssertTrue(pen.waitForExistence(timeout: 8), app.debugDescription)
        let beforeCopyStroke = try countDarkCenterPixels(canvasScreenshot { $0 == 0 })
        start.press(forDuration: 0.12, thenDragTo: end)
        let drawnCopy = try canvasScreenshot { $0 > beforeCopyStroke + 100 }
        keep(drawnCopy, "Editing the second drawing")
        XCTAssertGreaterThan(try countDarkCenterPixels(drawnCopy) - beforeCopyStroke, 100)
        back.tap()
        // Back flushes the second drawing asynchronously. Wait for navigation to
        // finish before killing the process, just as for the original drawing.
        XCTAssertTrue(item("New drawing").waitForExistence(timeout: 12), app.debugDescription)
        app.terminate()
        try openSharedGallery()
        item("Gallery options").tap()
        item("Select drawings").tap()
        item("Select visible drawings").tap()
        item("Export selected drawings").tap()
        item("Editable TipStroke project").tap()
        item("PNG").tap()
        item("Save").tap()
        item("Photos").tap()
        let batchSaved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !item("Export 2 drawings").exists && item("Export selected drawings").isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [batchSaved], timeout: 40), .completed, app.debugDescription)
    }

    #if targetEnvironment(simulator)
    // Use the actual Flutter editor, PhotoKit and Files provider. The Dart
    // tests separately exercise denied authorization, cancellation and alpha.
    func testHybridPngToPhotosAndFiles() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@ OR identifier == %@ OR value == %@", label, label, label)
            ).firstMatch
        }
        func ready(_ button: XCUIElement, timeout: TimeInterval = 25) {
            let available = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                button.exists && button.isEnabled && button.isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [available], timeout: timeout), .completed, app.debugDescription)
        }
        func tap(_ label: String) {
            let button = item(label)
            ready(button)
            button.tap()
        }
        tap("New drawing")
        let layout = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Single canvas' OR value == 'Single canvas' OR label == 'Page layout'")
        ).firstMatch
        ready(layout)
        layout.tap()
        tap("Hybrid · open canvas")
        tap("Create")
        tap("Watercolor Wash")
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.5))
        a.press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.5)))
        ready(item("Undo"))
        tap("Export visible canvas")
        tap("4×")
        let recompute = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Recompute watercolor'")
        ).firstMatch
        ready(recompute)
        recompute.tap()
        let save = item("Save PNG")
        tap("Save PNG")
        tap("Photos")
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        let deadline = Date().addingTimeInterval(120)
        while save.exists && Date() < deadline {
            if permission.exists {
                let allow = permission.buttons.matching(
                    NSPredicate(format: "label BEGINSWITH[c] 'Allow' OR label BEGINSWITH[c] 'Add'")
                ).firstMatch
                if allow.exists && allow.isHittable { allow.tap() }
            }
            if item("Could not save to Photos").exists { XCTFail(app.debugDescription); return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertFalse(save.exists, app.debugDescription)
        ready(item("Undo"))
        tap("Export visible canvas")
        tap("Save PNG")
        tap("Files")
        let filesSave = app.buttons["Save"].firstMatch
        XCTAssertTrue(filesSave.waitForExistence(timeout: 90), app.debugDescription)
        if !filesSave.isEnabled {
            let location = item(app.frame.width < 600 ? "On My iPhone" : "On My iPad")
            if location.exists && location.isHittable { location.tap() }
        }
        ready(filesSave)
        keep(app.screenshot(), "Hybrid PNG in Files")
        filesSave.tap()
        XCTAssertTrue(filesSave.waitForNonExistence(timeout: 90), app.debugDescription)
        XCTAssertTrue(save.waitForNonExistence(timeout: 30), app.debugDescription)
        ready(item("Undo"))
    }
    #endif

    func testGallerySettingsReadDeviceLog() {
        let app = XCUIApplication()
        app.launch()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).firstMatch
        }
        let gear = item("Settings")
        XCTAssertTrue(gear.waitForExistence(timeout: 25), app.debugDescription)
        gear.tap()
        // Flutter can combine the settings title and subtitle into a single label.
        let about = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@", "About and privacy")).firstMatch
        XCTAssertTrue(about.waitForExistence(timeout: 8), app.debugDescription)
        about.tap()
        let log = item("Crash and debug log")
        XCTAssertTrue(log.waitForExistence(timeout: 8), app.debugDescription)
        log.tap()
        let copy = item("Copy log")
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            copy.exists && copy.isEnabled && copy.isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 12), .completed, app.debugDescription)
        item("Close").tap()
    }

    #if targetEnvironment(simulator)
    func testVaultRequiresAuthenticationAgainAfterReturningFromHome() {
        continueAfterFailure = false
        let authentication = LAContext()
        var policyError: NSError?
        let enrolled = authentication.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &policyError)
        XCTAssertTrue(enrolled, "Simulator biometric enrollment failed: \(String(describing: policyError))")
        XCTAssertTrue(authentication.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError),
            "Device owner authentication unavailable: \(String(describing: policyError))")
        let app = XCUIApplication()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()
        func item(_ label: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(
                format: "label == %@ OR identifier == %@", label, label
            )).firstMatch
        }
        let create = item("New drawing")
        XCTAssertTrue(create.waitForExistence(timeout: 25), app.debugDescription)
        let vault = item("Vault")
        func authenticate(retryAfterFailure: (() -> Void)? = nil, until completed: @escaping () -> Bool) {
            var retries = 0
            var retryAfter = Date.distantPast
            let opened = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                if completed() { return true }
                // On a cold simulator the OS may time out launching its own
                // authentication UI. On the iPad the service first activated
                // 24 seconds after the second rejected request. Give it time
                // to launch before the final attempt at the same user action.
                if let action = retryAfterFailure, retries < 2, Date() >= retryAfter,
                   item("Authentication failure.").exists {
                    retries += 1
                    retryAfter = Date().addingTimeInterval(35)
                    action()
                    return false
                }
                // Privacy consent can belong to the app or SpringBoard. Its Face ID
                // explanation may be a child label of an otherwise unnamed alert.
                for host in [app, system] {
                    let alert = host.alerts.firstMatch
                    if alert.exists {
                        for label in ["Allow", "OK"] where alert.buttons[label].exists {
                            alert.buttons[label].tap()
                            break
                        }
                    }
                }
                return false
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [opened], timeout: retryAfterFailure == nil ? 35 : 100), .completed,
                "\(app.debugDescription)\nSystem UI: \(system.debugDescription)")
        }
        let options = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@", "Options for "))
        // Reuse a gallery drawing from the export check. When run in isolation
        // on a fresh install, create one using the default name.
        if !options.firstMatch.waitForExistence(timeout: 5) {
            create.tap()
            let confirm = item("Create")
            XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
            confirm.tap()
            let back = item("Back")
            XCTAssertTrue(back.waitForExistence(timeout: 15), app.debugDescription)
            back.tap()
        }
        let drawingOptions = options.firstMatch
        XCTAssertTrue(drawingOptions.waitForExistence(timeout: 12), app.debugDescription)
        let drawingLabel = drawingOptions.label
        let sameName = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", drawingLabel))
        let originalCount = sameName.count
        func moveDrawing() {
            sameName.firstMatch.tap()
            let move = item("Move to vault")
            XCTAssertTrue(move.waitForExistence(timeout: 8), app.debugDescription)
            move.tap()
        }
        moveDrawing()
        authenticate(retryAfterFailure: moveDrawing) {
            sameName.count == originalCount - 1 && create.exists && create.isHittable
        }
        // The empty gallery has no scroll view. The gesture belongs to the
        // gallery body immediately below the toolbar in either layout.
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: 16, dy: create.frame.maxY - app.frame.minY + 24))
        let end = start.withOffset(CGVector(dx: 0, dy: 90))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1.1)
        authenticate { vault.exists && vault.isHittable }
        XCUIDevice.shared.press(.home)
        app.activate()
        let unlock = item("Unlock vault")
        XCTAssertTrue(unlock.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(vault.exists)
        unlock.tap()
        authenticate { vault.exists && vault.isHittable }
        item("Vault passcode").tap()
        let pin = "951370"
        func enterPin(_ title: String, _ action: String) {
            XCTAssertTrue(item(title).waitForExistence(timeout: 10), app.debugDescription)
            let field = app.secureTextFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10), app.debugDescription)
            field.tap()
            field.typeText(pin)
            // XCUI can finish injecting keystrokes before Flutter has received
            // the final editing update. Wait for the masked length, never log it.
            let entered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                (field.value as? String)?.count == pin.count && item(action).isHittable
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [entered], timeout: 15), .completed)
            item(action).tap()
        }
        enterPin("Choose vault passcode", "Continue")
        enterPin("Confirm vault passcode", "Save")
        XCTAssertTrue(item("Vault passcode").waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(unlock.waitForExistence(timeout: 10))
        unlock.tap()
        let forgot = item("Forgot passcode?")
        XCTAssertTrue(forgot.waitForExistence(timeout: 10))
        forgot.tap()
        item("Start 24-hour wait").tap()
        let cancelReset = item("Cancel reset")
        // The system can present the notification prompt over the app or
        // SpringBoard. Wait for the actual cancellation control in either case.
        let allowNotifications = NSPredicate(format: "label BEGINSWITH[c] 'Allow'")
        let requested = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            if cancelReset.exists && cancelReset.isHittable { return true }
            for host in [app, system] {
                let allow = host.alerts.buttons.matching(allowNotifications).firstMatch
                if allow.exists && allow.isHittable {
                    allow.tap()
                    break
                }
            }
            return false
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [requested], timeout: 90), .completed,
            "\(app.debugDescription)\nSystem UI: \(system.debugDescription)")
        cancelReset.tap()
        XCTAssertTrue(item("Start 24-hour wait").waitForExistence(timeout: 10))
        item("Cancel").tap()
        unlock.tap()
        enterPin("Forgot passcode?", "Unlock")
        XCTAssertTrue(vault.waitForExistence(timeout: 10), app.debugDescription)
        let restore = item("Return to gallery")
        XCTAssertTrue(restore.waitForExistence(timeout: 10), app.debugDescription)
        restore.tap()
        XCTAssertTrue(item("No drawings in the vault").waitForExistence(timeout: 10))
        item("Back").tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            create.exists && sameName.count == originalCount
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 10), .completed, app.debugDescription)
    }
    #endif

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
