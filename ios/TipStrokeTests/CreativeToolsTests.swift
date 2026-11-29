import XCTest
import UIKit
import TipStrokeShared
@testable import TipStroke

final class CreativeToolsTests: XCTestCase {
    private func rgba(_ document: RasterDocument, _ x: Int, _ y: Int, layer: UUID? = nil) throws -> UInt32 {
        try TilePixels(document.pixels[layer ?? document.activeLayer] ?? [:]).rgba(x, y)
    }
    private func dot(_ document: RasterDocument, _ x: CGFloat, _ y: CGFloat, color: UIColor = .black) throws {
        _ = try document.paint(from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y), radius: 5, color: color, erasing: false)
    }
    func testLassoPreviewShrinksAndCancellationRestoresOriginal() throws {
        let doc = RasterDocument(name: "Live", width: 512, height: 512)
        XCTAssertTrue(doc.beginStroke())
        try doc.paintPath(CGPath(rect: CGRect(x: 20, y: 20, width: 300, height: 100), transform: nil), color: .red, width: 0, filled: true)
        XCTAssertNotEqual(try rgba(doc, 280, 50), 0)
        doc.resetStrokePreview()
        try doc.paintPath(CGPath(rect: CGRect(x: 20, y: 20, width: 40, height: 40), transform: nil), color: .red, width: 0, filled: true)
        XCTAssertEqual(try rgba(doc, 280, 50), 0)
        doc.endStroke(cancelled: false)
        XCTAssertNotEqual(try rgba(doc, 30, 30), 0)
        doc.undo(); XCTAssertEqual(try rgba(doc, 30, 30), 0)
        doc.redo(); XCTAssertNotEqual(try rgba(doc, 30, 30), 0)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 400, 400)
        doc.endStroke(cancelled: true); XCTAssertEqual(try rgba(doc, 400, 400), 0)
    }
    func testPaintInsidePreservesSoftAlphaAndDoesNotGrowTiles() throws {
        let doc = RasterDocument(name: "Inside", width: 512, height: 512)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 20, 20, color: UIColor.red.withAlphaComponent(0.4)); doc.endStroke(cancelled: false)
        let alpha = try rgba(doc, 20, 20) & 255
        doc.paintInside = true
        XCTAssertTrue(doc.beginStroke())
        _ = try doc.paint(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 300, y: 20), radius: 10, color: .blue, erasing: false)
        doc.endStroke(cancelled: false)
        XCTAssertEqual(try rgba(doc, 20, 20) & 255, alpha)
        XCTAssertEqual(try rgba(doc, 40, 20), 0)
        XCTAssertEqual(doc.pixels[doc.activeLayer]?.count, 1)
    }
    func testMirrorCopiesUndoTogetherAndClipInDocumentCoordinates() throws {
        let doc = RasterDocument(name: "Mirror", width: 512, height: 512)
        doc.mirrorCopies = 2; doc.mirrorCenter = CGPoint(x: 256, y: 256)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 20, 40); doc.endStroke(cancelled: false)
        XCTAssertNotEqual(try rgba(doc, 20, 40), 0); XCTAssertNotEqual(try rgba(doc, 492, 40), 0)
        doc.undo(); XCTAssertEqual(try rgba(doc, 492, 40), 0); XCTAssertEqual(try rgba(doc, 20, 40), 0)
        doc.selection = CanvasSelection(path: CGPath(rect: CGRect(x: 0, y: 0, width: 100, height: 100), transform: nil))
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 20, 40); doc.endStroke(cancelled: false)
        XCTAssertNotEqual(try rgba(doc, 20, 40), 0); XCTAssertEqual(try rgba(doc, 492, 40), 0)
    }
    func testMirrorEraseChangesBothLivePixelsAndCancelRestoresThem() throws {
        let doc = RasterDocument(name: "Mirror erase", width: 512, height: 256)
        doc.mirrorCopies = 2; doc.mirrorCenter = CGPoint(x: 256, y: 128)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 20, 40); doc.endStroke(cancelled: false)
        XCTAssertTrue(doc.beginStroke())
        let point = CGPoint(x: 20, y: 40)
        _ = try doc.paint(from: point, to: point, radius: 10, color: .black, erasing: true)
        for x in [20, 492] { XCTAssertEqual(try rgba(doc, x, 40), 0) }
        doc.endStroke(cancelled: true)
        for x in [20, 492] { XCTAssertNotEqual(try rgba(doc, x, 40), 0) }
    }
    func testAirbrushCoverageDoesNotBuildUpAtEventBoundaries() throws {
        let doc = RasterDocument(name: "Airbrush", width: 512, height: 64)
        let brush = StrokeCoverage()
        XCTAssertTrue(doc.beginStroke())
        let start = CGPoint(x: 240, y: 32), end = CGPoint(x: 270, y: 32)
        _ = try brush.paint(document: doc, from: start, to: end, radius: 8, alpha: 0.5, hardness: 0.5, color: .red)
        let initial = try rgba(doc, 256, 32)
        _ = try brush.paint(document: doc, from: end, to: start, radius: 8, alpha: 0.5, hardness: 0.5, color: .red)
        XCTAssertEqual(initial & 255, 128)
        XCTAssertEqual(try rgba(doc, 256, 32), initial)
        doc.endStroke(cancelled: true)
        XCTAssertEqual(try rgba(doc, 256, 32), 0)
    }
    func testSweptTipsStayConnectedAcrossSparseEventsAndTileEdges() throws {
        for id in ["ink-v1", "jetpack-round-v1", "calligraphy-v1"] {
            let brush = NativeBrush.companion.builtIn(id: id)
            XCTAssertTrue(brush.usesSweptTip)
            func stroke(_ xs: [Int]) throws -> TilePixels {
                let doc = RasterDocument(name: id, width: 512, height: 64)
                XCTAssertTrue(doc.beginStroke())
                let coverage = StrokeCoverage()
                var previous: CGPoint?
                for x in xs {
                    let point = CGPoint(x: CGFloat(x), y: 32.5)
                    _ = try coverage.paintTip(document: doc, brush: brush, from: previous ?? point, to: point,
                        size: 16, pressure: 0.35, tilt: 0, roll: 0, speed: 1, opacity: 0.4, color: .red, erasing: false)
                    previous = point
                }
                doc.endStroke(cancelled: false)
                return TilePixels(doc.pixels[doc.activeLayer] ?? [:])
            }
            let sparse = try stroke([180, 330])
            let dense = try stroke(Array(stride(from: 180, through: 330, by: 3)))
            for x in 183...327 {
                let value = try sparse.rgba(x, 32)
                XCTAssertGreaterThan(value & 255, 10, id)
                XCTAssertEqual(value, try dense.rgba(x, 32), id)
            }
        }
    }

    func testInkEraserSweepsToFullTransparency() throws {
        let doc = RasterDocument(name: "Erase", width: 512, height: 64)
        XCTAssertTrue(doc.beginStroke())
        try doc.paintPath(CGPath(rect: doc.bounds, transform: nil), color: .red, width: 1, filled: true)
        doc.endStroke(cancelled: false)
        XCTAssertTrue(doc.beginStroke())
        let ink = NativeBrush.companion.builtIn(id: "ink-v1").asEraser()
        _ = try StrokeCoverage().paintTip(document: doc, brush: ink, from: CGPoint(x: 180, y: 32),
            to: CGPoint(x: 330, y: 32), size: 12, pressure: 1, tilt: 0, roll: 0, speed: 1,
            opacity: 1, color: .black, erasing: true)
        doc.endStroke(cancelled: false)
        let pixels = TilePixels(doc.pixels[doc.activeLayer] ?? [:])
        for x in 180...330 { XCTAssertEqual(try pixels.rgba(x, 32), 0) }
        doc.undo()
        XCTAssertEqual(try rgba(doc, 256, 32) & 255, 255)
    }

    func testTiltedPencilCrossesTileAndRetracesWithoutDarkSeams() throws {
        let brush = NativeBrush.companion.builtIn(id: "pencil-v1")
        let graphite = GraphiteRenderer()
        let doc = RasterDocument(name: "Graphite", width: 512, height: 96)
        XCTAssertTrue(doc.beginStroke())
        func mark(_ x: CGFloat) throws {
            _ = try graphite.paint(document: doc, brush: brush, point: CGPoint(x: x, y: 48),
                size: 32, pressure: 0.6, tilt: 1.2, angle: 0.7, speed: 1, color: .black, opacity: 0.5)
        }
        try mark(190); try mark(325)
        let before = TilePixels(doc.pixels[doc.activeLayer] ?? [:])
        try mark(190)
        let after = TilePixels(doc.pixels[doc.activeLayer] ?? [:])
        for x in 195...320 {
            let first = try before.rgba(x, 48) & 255
            XCTAssertGreaterThan(first, 0)
            XCTAssertLessThanOrEqual(abs(Int(try after.rgba(x, 48) & 255) - Int(first)), 1)
        }
        doc.endStroke(cancelled: true)
        XCTAssertEqual(try rgba(doc, 256, 48), 0)
    }

    func testShadowPullUsesSelectionAsSourceAndCancelRestores() throws {
        let doc = RasterDocument(name: "Shadow", width: 512, height: 256)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 250, 30); doc.endStroke(cancelled: false)
        doc.selection = CanvasSelection(path: CGPath(rect: CGRect(x: 240, y: 20, width: 20, height: 20), transform: nil))
        let source = try doc.shadowSource(color: .blue)
        XCTAssertTrue(doc.beginStroke(mirrored: false)); try doc.paintShadow(source, offset: CGPoint(x: 20, y: 0))
        XCTAssertNotEqual(try rgba(doc, 270, 30), 0)
        doc.resetStrokePreview(); try doc.paintShadow(source, offset: CGPoint(x: 40, y: 0))
        XCTAssertEqual(try rgba(doc, 270, 30), 0); XCTAssertNotEqual(try rgba(doc, 290, 30), 0)
        doc.endStroke(cancelled: true)
        XCTAssertEqual(try rgba(doc, 290, 30), 0); XCTAssertNotEqual(try rgba(doc, 250, 30), 0)
    }
    func testColorPushCrossesTileBoundaryAndIsUndoable() throws {
        let doc = RasterDocument(name: "Push", width: 512, height: 256)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 251, 30, color: .red); doc.endStroke(cancelled: false)
        let old = try rgba(doc, 260, 30)
        XCTAssertTrue(doc.beginStroke(mirrored: false))
        try doc.pushColor(from: CGPoint(x: 251, y: 30), to: CGPoint(x: 260, y: 30), radius: 24, strength: 1)
        doc.endStroke(cancelled: false)
        XCTAssertGreaterThan(try rgba(doc, 260, 30) & 255, old & 255)
        doc.undo(); XCTAssertEqual(try rgba(doc, 260, 30), old)
    }
    func testBlurHaloAndPreviewDoNotMutateSource() throws {
        let doc = RasterDocument(name: "Blur", width: 512, height: 256)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 255, 30, color: .red); doc.endStroke(cancelled: false)
        let before = try rgba(doc, 264, 30)
        var settings = EffectSettings(); settings.radius = 8
        let tiles = try RasterDocument.effectTiles(doc.snapshot(), layer: doc.activeLayer, selection: nil, settings: settings)
        XCTAssertEqual(try rgba(doc, 264, 30), before)
        XCTAssertGreaterThan(try TilePixels(tiles).rgba(261, 30) & 255, 0)
        // Prepared pixels must ignore session mirror settings, preserving the preview exactly.
        doc.mirrorCopies = 4
        try doc.replacePreparedTiles(tiles)
        XCTAssertEqual(try rgba(doc, 261, 30), try TilePixels(tiles).rgba(261, 30))
        doc.undo(); XCTAssertEqual(try rgba(doc, 264, 30), before)
    }
    func testImageMotionPreviewAndApplyKeepOriginalForUndo() throws {
        let doc = RasterDocument(name: "Image blur", width: 96, height: 96)
        let input = try RasterDocument.context(width: 96, height: 96)
        input.setFillColor(UIColor.red.cgColor)
        input.fill(CGRect(x: 40, y: 40, width: 10, height: 10))
        try doc.importPhoto(PhotoSource(image: XCTUnwrap(input.makeImage())), name: "Photo")
        let original = try XCTUnwrap(doc.record.layers.last)
        let session = LiveEffectSession(doc, layer: original)
        var settings = EffectSettings(); settings.kind = 1; settings.radius = 24
        func alpha(_ image: CGImage, _ x: Int, _ y: Int) throws -> UInt8 {
            let context = try RasterDocument.context(width: image.width, height: image.height)
            RasterDocument.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context.data!.assumingMemoryBound(to: UInt8.self)[y * context.bytesPerRow + x * 4 + 3]
        }
        let horizontal = try session.preview(settings.shared)
        XCTAssertGreaterThan(try alpha(horizontal, 57, 44), 0)
        settings.angle = 90
        let vertical = try session.preview(settings.shared)
        XCTAssertEqual(try alpha(vertical, 57, 44), 0)
        XCTAssertGreaterThan(try alpha(vertical, 44, 57), 0)
        XCTAssertEqual(doc.activeLayer, original.id)
        let tiles = try RasterDocument.effectTiles(session.snapshot, layer: original.id, selection: nil, settings: settings)
        try doc.installFilteredImage(tiles, original: original)
        XCTAssertFalse(try XCTUnwrap(doc.record.layers.first { $0.id == original.id }).visible)
        XCTAssertGreaterThan(try rgba(doc, 44, 57) & 255, 0)
        doc.undo()
        XCTAssertEqual(doc.activeLayer, original.id)
        XCTAssertTrue(try XCTUnwrap(doc.record.layers.first { $0.id == original.id }).visible)
        XCTAssertNotNil(doc.activePhoto)
    }

    func testFilteringAnimatedClipSourcePreservesCoverageOnlyOnEditedFrame() throws {
        let doc = RasterDocument(name: "Animated clip", width: 96, height: 96)
        let context = try RasterDocument.context(width: 96, height: 96)
        context.setFillColor(UIColor.red.cgColor)
        context.fill(CGRect(x: 24, y: 24, width: 48, height: 48))
        try doc.importPhoto(PhotoSource(image: XCTUnwrap(context.makeImage())), name: "Mask")
        let source = try XCTUnwrap(doc.record.layers.last)
        XCTAssertTrue(doc.addLayer())
        doc.record.layers[doc.record.layers.count - 1].clipSource = source.id
        doc.enableAnimation()
        try doc.addFrame(copy: true)
        // An empty filtered result makes any direct rendering of the original visible to this check.
        try doc.installFilteredImage([:], original: source)
        let snapshot = doc.snapshot()
        XCTAssertEqual(snapshot.record.schemaVersion, 9)
        let mask = try XCTUnwrap(RasterDocument.layerTile(snapshot, id: source.id, key: TileKey(x: 0, y: 0)))
        XCTAssertGreaterThan(try TilePixels([TileKey(x: 0, y: 0): mask]).rgba(48, 48) & 255, 0)
        let frame = try RasterDocument.context(width: 96, height: 96)
        try RasterDocument.composite(snapshot, in: frame, visible: doc.bounds)
        XCTAssertEqual(frame.data!.assumingMemoryBound(to: UInt8.self)[48 * frame.bytesPerRow + 48 * 4 + 3], 0)
        doc.installFrame(0)
        XCTAssertNotEqual(doc.record.layers.first(where: { $0.id == source.id })?.photo?.coverageOnly, true)
    }

    func testColorizeHintsRecipeSaveReopenAndCompoundUndo() throws {
        let doc = RasterDocument(name: "Colorize", width: 64, height: 64)
        let source = doc.activeLayer
        doc.record.layers[0].reference = true // Hints must not be clipped to the line-art reference.
        let output = try doc.createColorizeMask()
        let hints = doc.activeLayer, recipe = try doc.colorizeRecipe(output)
        XCTAssertTrue(doc.beginStroke()); try dot(doc, 20, 20, color: .red); doc.endStroke(cancelled: false)
        XCTAssertNotEqual(try rgba(doc, 20, 20), 0)
        let tiles = try RasterDocument.colorizeTiles(doc.snapshot(), recipe: recipe)
        try doc.applyColorize(tiles, output: output, recipe: recipe)
        XCTAssertFalse(doc.record.layers.first { $0.id == hints }!.visible)
        XCTAssertEqual(doc.activeLayer, output)
        XCTAssertGreaterThan(try rgba(doc, 40, 40) & 255, 0)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root); try store.save(doc.snapshot())
        let reopened = RasterDocument(snapshot: try store.load(doc.record.id))
        let restored = try reopened.colorizeRecipe(output)
        XCTAssertEqual(restored.lineArtId, source.uuidString); XCTAssertEqual(restored.hintsId, hints.uuidString)
        XCTAssertEqual(reopened.record.schemaVersion, 4)
        doc.undo(); XCTAssertTrue(doc.record.layers.first { $0.id == hints }!.visible)
        XCTAssertTrue(doc.pixels[output]?.isEmpty ?? true)
        doc.redo(); XCTAssertGreaterThan(try rgba(doc, 40, 40, layer: output) & 255, 0)
        try doc.deleteLayer(hints)
        XCTAssertThrowsError(try doc.colorizeRecipe(output))
        XCTAssertGreaterThan(try rgba(doc, 40, 40, layer: output) & 255, 0)
    }
    func testMangaPatternsStayRegisteredAcrossStrokes() throws {
        let brush = NativeBrush.companion.builtIn(id: "manga-dots-30-v1")
        XCTAssertTrue(brush.usesStamps)
        let renderer = try NativeStampRenderer(brush: brush)
        let doc = RasterDocument(name: "Tone", width: 512, height: 256)
        for x in [240, 272] {
            let path = brush.path(size: 48, opacity: 1)
            XCTAssertTrue(doc.beginStroke())
            let stamps = path.append(x: Float(x), y: 32, pressure: 1, tilt: 0, time: 0)
            _ = try renderer.paint(stamps, color: .black, document: doc, erasing: false)
            doc.endStroke(cancelled: false)
        }
        for x in 235..<245 { for y in 27..<37 {
            XCTAssertEqual(try rgba(doc, x, y), try rgba(doc, x + 32, y))
        } }
    }
}
