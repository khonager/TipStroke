import XCTest
import UIKit
import TipStrokeShared
@testable import TipStroke

final class SharedControlsTests: XCTestCase {
    private final class Actions: NSObject, AppleEditorActions {
        var brush: NativeBrush?
        var finger = false
        func strokePreview(brush: NativeBrush, eraser: Bool) -> Data? { try? BrushSpecimen.image(brush, eraser: eraser) }
        func eraserChanged() {}
        func brushChanged(brush: NativeBrush) { self.brush = brush }
        func colorChanged(red: Float, green: Float, blue: Float) {}
        func swatchDrag(x: Float, y: Float, red: Float, green: Float, blue: Float, ended: Bool, cancelled: Bool) {}
        func fingerDrawingChanged(enabled: Bool) { finger = enabled }
    }

    func testLinkedKotlinPresetsAndRestoreDriveNativeSettings() {
        let actions = Actions()
        let bridge = AppleEditorBridge(actions: actions)
        bridge.restore(id: "pencil-v1", size: 32, opacity: 0.75, finger: true)
        XCTAssertEqual(actions.brush?.engine, "PENCIL")
        XCTAssertEqual(actions.brush?.size, 32)
        XCTAssertEqual(actions.brush?.opacity, 0.75)
        XCTAssertTrue(actions.finger)
        let saved = bridge.brushData()
        bridge.selectBrush(id: "airbrush-v1")
        XCTAssertEqual(actions.brush?.engine, "AIRBRUSH")
        XCTAssertTrue(bridge.restoreBrush(data: saved))
        XCTAssertEqual(actions.brush?.engine, "PENCIL")
        XCTAssertEqual(actions.brush?.size, 32)
        XCTAssertFalse(bridge.restoreBrush(data: "broken"))
    }

    func testNativeStrokePreviewsShowPaintAndErasure() throws {
        let ink = NativeBrush.companion.builtIn(id: "ink-v1")
        func pixels(eraser: Bool) throws -> [UInt8] {
            let data = try XCTUnwrap(try BrushSpecimen.image(ink, eraser: eraser))
            let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
            let context = try RasterDocument.context(width: image.width, height: image.height)
            RasterDocument.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return (0..<image.width).map { bytes[(image.width * image.height / 2 + $0) * 4] }
        }
        let paint = try pixels(eraser: false)
        XCTAssertGreaterThan(Int(paint.max()!) - Int(paint.min()!), 40)
        let erase = try pixels(eraser: true)
        // Inside the gray strip, the stroke cuts back through to charcoal.
        let strip = erase.dropFirst(4).dropLast(4)
        XCTAssertGreaterThan(Int(strip.max()!) - Int(strip.min()!), 40)
    }

    func testPixelSpecimensHaveDistinctGridMarksWithClearEnds() throws {
        var samples: [[UInt8]] = []
        for tip in [PixelTool.pencil, .line, .dither] {
            let data = try XCTUnwrap(BrushSpecimen.image(NativeBrush(preset: tip.preset), eraser: false))
            let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
            let context = try RasterDocument.context(width: image.width, height: image.height)
            RasterDocument.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let red = (0..<image.width * image.height).map { bytes[$0 * 4] }
            XCTAssertEqual(Set(red).count, 2, tip.displayName)
            for y in 0..<image.height {
                XCTAssertEqual(red[y * image.width], red[0])
                XCTAssertEqual(red[(y + 1) * image.width - 1], red[0])
            }
            XCTAssertFalse(samples.contains(red), tip.displayName)
            samples.append(red)
        }
    }

    @MainActor
    func testNativeZoomHidesPixelFolderAndPreservesPickedTip() throws {
        let editor = EditorController(document: RasterDocument(name: "Zoom test", width: 512, height: 512))
        editor.loadViewIfNeeded()
        editor.viewport.frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        editor.viewport.layoutIfNeeded()
        func folder(in view: UIView) -> UIView? {
            if view.accessibilityLabel == "Pixel tips" { return view }
            return view.subviews.lazy.compactMap { folder(in: $0) }.first
        }
        let shortcut = try XCTUnwrap(folder(in: editor.view))
        editor.viewport.fit()
        XCTAssertTrue(shortcut.isHidden)
        editor.pickedTip(id: PixelTool.line.tipId, eraser: false)
        editor.viewport.setZoomScale(8, animated: false)
        XCTAssertFalse(shortcut.isHidden)
        editor.viewport.fit()
        XCTAssertTrue(shortcut.isHidden)
        XCTAssertEqual(editor.viewport.canvas.mode, .pixelLine)
    }

    func testImportedStampSourceRendersAcrossTilesAndLibraryRoundTrips() throws {
        let actions = Actions()
        let bridge = AppleEditorBridge(actions: actions)
        XCTAssertTrue(bridge.setTexture(encoded: Data([255, 255, 255, 255]).base64EncodedString(), width: 2, height: 2, grain: false))
        let brush = try XCTUnwrap(actions.brush)
        XCTAssertTrue(brush.usesStamps)
        let document = RasterDocument(name: "Stamp", width: 512, height: 256)
        let renderer = try NativeStampRenderer(brush: brush)
        let path = brush.path(size: 20, opacity: 1)
        XCTAssertTrue(document.beginStroke())
        _ = try renderer.paint(path.append(x: 250, y: 30, pressure: 1, tilt: 0, time: 0), color: .red, document: document, erasing: false)
        _ = try renderer.paint(path.append(x: 270, y: 30, pressure: 1, tilt: 0, time: 0.1), color: .red, document: document, erasing: false)
        document.endStroke(cancelled: false)
        let pixels = TilePixels(document.pixels[document.activeLayer] ?? [:])
        XCTAssertGreaterThan(try pixels.rgba(255, 30) & 255, 100)
        XCTAssertGreaterThan(try pixels.rgba(256, 30) & 255, 100)
        let saved = bridge.brushData()
        XCTAssertTrue(bridge.importBrushes(data: saved))
        let restored = AppleEditorBridge(actions: Actions())
        XCTAssertTrue(restored.restoreLibrary(data: bridge.libraryData()))
        XCTAssertFalse(restored.importBrushes(data: "not a brush"))
    }

    func testStampEraserPreservesTransparentPartOfImportedTip() throws {
        let actions = Actions()
        let bridge = AppleEditorBridge(actions: actions)
        var mask = Data(repeating: 255, count: 16 * 16)
        for y in 5...10 { for x in 5...10 { mask[y * 16 + x] = 0 } }
        XCTAssertTrue(bridge.setTexture(encoded: mask.base64EncodedString(), width: 16, height: 16, grain: false))
        let brush = try XCTUnwrap(actions.brush)
        let document = RasterDocument(name: "Erase stamp", width: 128, height: 128)
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: CGPoint(x: 32, y: 64), to: CGPoint(x: 96, y: 64),
                               radius: 30, color: .red, erasing: false)
        document.endStroke(cancelled: false)
        let renderer = try NativeStampRenderer(brush: brush)
        XCTAssertTrue(document.beginStroke())
        _ = try renderer.paint(brush.path(size: 40, opacity: 1).append(x: 64, y: 64, pressure: 1, tilt: 0, time: 0),
                               color: .white, document: document, erasing: true)
        document.endStroke(cancelled: false)
        let pixels = TilePixels(document.pixels[document.activeLayer] ?? [:])
        XCTAssertEqual(try pixels.rgba(64, 64) & 255, 255)
        XCTAssertLessThan(try pixels.rgba(49, 64) & 255, 255)
    }

    @MainActor
    func testSharedPanelsCreateRealUIKitControllers() {
        let bridge = AppleEditorBridge(actions: Actions())
        let host = EditorController(document: RasterDocument(name: "Brush settings", width: 256, height: 256))
        let brush = bridge.settingsController(eraser: false, callbacks: host)
        let color = bridge.colorController()
        brush.loadViewIfNeeded(); color.loadViewIfNeeded()
        XCTAssertNotNil(brush.view)
        XCTAssertNotNil(color.view)
    }
}
