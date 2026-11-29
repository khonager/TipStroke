import XCTest
import UIKit
import ImageIO
@testable import TipStroke

final class RasterDocumentTests: XCTestCase {
    func testLargeCoverageStrokeSwapsTilesForUndoAndRedoAndCancelsOnOverflow() throws {
        let doc = RasterDocument(name: "Coverage", width: 4096, height: 2304)
        func stroke(count: Int) throws {
            let coverage = StrokeCoverage()
            XCTAssertTrue(doc.beginStroke())
            do {
                for i in 0..<count {
                    let point = CGPoint(x: (i % 16) * 256 + 8, y: (i / 16) * 256 + 8)
                    _ = try coverage.paint(document: doc, from: point, to: point, radius: 2,
                                           alpha: 1, hardness: 1, color: .black)
                }
                doc.endStroke(cancelled: false)
            } catch {
                doc.endStroke(cancelled: true)
                throw error
            }
        }
        try stroke(count: 128)
        let layer = doc.activeLayer
        let original = try XCTUnwrap(doc.pixels[layer])
        XCTAssertEqual(original.count, 128)
        for _ in 0..<2 {
            doc.undo()
            XCTAssertTrue(doc.pixels[layer]?.isEmpty == true)
            doc.redo()
            XCTAssertTrue(original.allSatisfy { doc.pixels[layer]?[$0.key] === $0.value })
        }
        XCTAssertThrowsError(try stroke(count: 129))
        XCTAssertEqual(doc.pixels[layer]?.count, 128)
        XCTAssertTrue(original.allSatisfy { doc.pixels[layer]?[$0.key] === $0.value })
    }

    func testStillExportCodecsAndScale() throws {
        let doc = RasterDocument(name: "Export", width: 64, height: 32)
        for format in StillExport.Format.allCases {
            let url = try ProjectStore.shared.exportImage(doc.snapshot(),
                options: StillExport(format: format, scale: 0.5, quality: 0.75, transparent: true, name: "Page"))
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let image = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
            XCTAssertEqual(image.width, 32)
            XCTAssertEqual(image.height, 16)
            XCTAssertEqual(url.lastPathComponent, "Page." + format.rawValue)
        }
    }

    func testResizeMovesSparsePixelsAcrossTileBoundaryAndUndoes() throws {
        let doc = RasterDocument(name: "Crop", width: 512, height: 64)
        XCTAssertTrue(doc.beginStroke())
        let p = CGPoint(x: 250, y: 12)
        _ = try doc.paint(from: p, to: p, radius: 3, color: .red, erasing: false)
        doc.endStroke(cancelled: false)
        try doc.resize(width: 530, height: 80, left: -18, top: -16)
        let moved = TilePixels(doc.pixels[doc.activeLayer] ?? [:])
        XCTAssertEqual(try moved.rgba(268, 28), 0xff0000ff)
        XCTAssertEqual(try moved.rgba(250, 12), 0)
        doc.undo()
        XCTAssertEqual(doc.record.width, 512)
        XCTAssertEqual(try TilePixels(doc.pixels[doc.activeLayer] ?? [:]).rgba(250,12), 0xff0000ff)
    }

    func testTileBoundsClipNegativeCoordinatesAndExactEdges() {
        XCTAssertEqual(TileKey.intersecting(CGRect(x: -20, y: -20, width: 276, height: 276), width: 512, height: 512), [TileKey(x: 0, y: 0)])
        XCTAssertEqual(Set(TileKey.intersecting(CGRect(x: 255, y: 255, width: 2, height: 2), width: 512, height: 512)),
                       Set([TileKey(x: 0, y: 0), TileKey(x: 1, y: 0), TileKey(x: 0, y: 1), TileKey(x: 1, y: 1)]))
        XCTAssertTrue(TileKey.intersecting(CGRect(x: 512, y: 0, width: 10, height: 10), width: 512, height: 512).isEmpty)
    }

    func testCrossTileStrokeUndoRedoAndCancellation() throws {
        let document = RasterDocument(name: "Test", width: 1024, height: 1024)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 240, y: 30), to: CGPoint(x: 275, y: 30))
        document.endStroke(cancelled: false)
        XCTAssertEqual(document.pixels[document.activeLayer]?.count, 2)
        XCTAssertGreaterThan(try alpha(document, x: 255, y: 30), 200)
        XCTAssertGreaterThan(try alpha(document, x: 256, y: 30), 200)
        document.undo()
        XCTAssertEqual(document.pixels[document.activeLayer]?.count, 0)
        document.redo()
        XCTAssertGreaterThan(try alpha(document, x: 260, y: 30), 200)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 700, y: 700), to: CGPoint(x: 720, y: 720))
        document.endStroke(cancelled: true)
        XCTAssertEqual(document.pixels[document.activeLayer]?.count, 2)
    }

    func testEraseIsTransparentAndUndoRestoresPixels() throws {
        let document = RasterDocument(name: "Erase", width: 512, height: 512)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 30, y: 20), to: CGPoint(x: 80, y: 20))
        document.endStroke(cancelled: false)
        let original = try alpha(document, x: 50, y: 20)
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: CGPoint(x: 50, y: 20), to: CGPoint(x: 50, y: 20), radius: 10, color: .black, erasing: true)
        document.endStroke(cancelled: false)
        XCTAssertEqual(try alpha(document, x: 50, y: 20), 0)
        document.undo()
        XCTAssertEqual(try alpha(document, x: 50, y: 20), original)
        document.redo()
        XCTAssertEqual(try alpha(document, x: 50, y: 20), 0)
    }

    func testSaveSnapshotsAreImmutableAndRoundTripCoordinates() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        let document = RasterDocument(name: "Round trip", width: 512, height: 512)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 20, y: 15), to: CGPoint(x: 80, y: 15))
        document.endStroke(cancelled: false)
        let snapshot = document.snapshot()
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 20, y: 200), to: CGPoint(x: 80, y: 200))
        document.endStroke(cancelled: false)
        try store.save(snapshot)
        let reopened = RasterDocument(snapshot: try store.load(snapshot.record.id))
        XCTAssertGreaterThan(try alpha(reopened, x: 30, y: 15), 200)
        XCTAssertEqual(try alpha(reopened, x: 30, y: 200), 0)
        XCTAssertEqual(try store.list().map(\.id), [document.record.id])
        try store.save(document.snapshot())
        let latest = RasterDocument(snapshot: try store.load(document.record.id))
        XCTAssertGreaterThan(try alpha(latest, x: 30, y: 200), 200)
        XCTAssertEqual(try store.list().count, 1)
    }

    func testFailedSaveKeepsPreviousRevision() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        let document = RasterDocument(name: "Keep me", width: 512, height: 512)
        try store.save(document.snapshot())
        var broken = document.snapshot()
        broken.record.name = "Should not be published"
        broken.record.layers[0].tiles = [TileKey(x: 0, y: 0)]
        XCTAssertThrowsError(try store.save(broken))
        XCTAssertEqual(try store.load(document.record.id).record.name, "Keep me")
    }

    func testCorruptTileFailsLoadInsteadOfReturningBlankCanvas() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        let document = RasterDocument(name: "Corrupt", width: 512, height: 512)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 20, y: 15), to: CGPoint(x: 80, y: 15))
        document.endStroke(cancelled: false)
        try store.save(document.snapshot())
        let folder = root.appendingPathComponent(document.record.id.uuidString)
        let revision = try String(contentsOf: folder.appendingPathComponent("current"), encoding: .utf8)
        let tile = folder.appendingPathComponent(revision).appendingPathComponent(document.activeLayer.uuidString).appendingPathComponent("0_0.png")
        try Data("broken".utf8).write(to: tile)
        XCTAssertThrowsError(try store.load(document.record.id))
    }

    func testLayersDoNotFlattenAndHiddenLayerRejectsInput() throws {
        let document = RasterDocument(name: "Layers", width: 512, height: 512)
        let original = document.activeLayer
        XCTAssertTrue(document.beginStroke()); try paint(document, from: .init(x: 40, y: 40), to: .init(x: 60, y: 40)); document.endStroke(cancelled: false)
        XCTAssertTrue(document.addLayer())
        XCTAssertNotEqual(document.activeLayer, original)
        XCTAssertNil(document.pixels[document.activeLayer])
        document.record.layers[1].visible = false
        XCTAssertFalse(document.beginStroke())
        try document.deleteLayer(document.activeLayer)
        XCTAssertEqual(document.activeLayer, original)
        XCTAssertTrue(document.canUndo)
        document.undo()
        XCTAssertEqual(document.record.layers.count, 2)
        document.redo()
        XCTAssertEqual(document.record.layers.count, 1)
        XCTAssertGreaterThan(try alpha(document, x: 50, y: 40), 200)
    }

    func testFutureVersionsAndUnsafeTileIndicesAreRejected() {
        var record = DocumentRecord()
        record.schemaVersion = 100
        XCTAssertThrowsError(try record.validate())
        record.schemaVersion = 1
        record.layers[0].tiles = [TileKey(x: Int.max, y: 0)]
        XCTAssertThrowsError(try record.validate())
        record.layers[0].tiles = [TileKey(x: -1, y: 0)]
        XCTAssertThrowsError(try record.validate())
    }

    func testOversizedStrokeCanBeCancelledWithoutLosingPreviousArtwork() throws {
        let document = RasterDocument(name: "Budget", width: 4096, height: 4096)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: .init(x: 10, y: 10), to: .init(x: 30, y: 10))
        document.endStroke(cancelled: false)
        XCTAssertTrue(document.beginStroke())
        XCTAssertThrowsError(try document.paint(from: .zero, to: CGPoint(x: 4095, y: 4095), radius: 8, color: .black, erasing: false))
        document.endStroke(cancelled: true)
        XCTAssertEqual(document.pixels[document.activeLayer]?.count, 1)
        XCTAssertGreaterThan(try alpha(document, x: 20, y: 10), 200)
    }

    func testOpeningLayerSettingsWithoutChangingAnythingKeepsRedo() throws {
        let document = RasterDocument(name: "No-op settings", width: 256, height: 256)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: .init(x: 20, y: 20), to: .init(x: 40, y: 20))
        document.endStroke(cancelled: false); document.undo()
        document.beginMetadataEdit(); document.endMetadataEdit()
        XCTAssertTrue(document.canRedo)
        XCTAssertFalse(document.canUndo)
        document.redo(); XCTAssertGreaterThan(try alpha(document, x: 30, y: 20), 200)
    }

    func testLayerLocksAndAlphaLockPreserveTransparency() throws {
        let document = RasterDocument(name: "Locks", width: 512, height: 512)
        document.record.layers[0].locked = true
        XCTAssertFalse(document.beginStroke())
        document.record.layers[0].locked = false
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 60, y: 40))
        document.endStroke(cancelled: false)
        document.record.layers[0].alphaLocked = true
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 50, y: 40), to: .init(x: 400, y: 40), radius: 10, color: .red, erasing: false)
        document.endStroke(cancelled: false)
        XCTAssertGreaterThan(try alpha(document, x: 50, y: 40), 200)
        XCTAssertEqual(try alpha(document, x: 80, y: 40), 0)
        XCTAssertEqual(document.pixels[document.activeLayer]?.count, 1)
        let sampled = try XCTUnwrap(document.color(at: .init(x: 50, y: 40)))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, a: CGFloat = 0
        sampled.getRed(&red, green: &green, blue: &blue, alpha: &a)
        XCTAssertGreaterThan(red, 0.9); XCTAssertLessThan(green, 0.1)
    }

    func testDuplicateLayerKeepsIdentityAndIndependentPaintThroughUndo() throws {
        let document = RasterDocument(name: "Duplicate", width: 512, height: 512)
        let original = document.activeLayer
        XCTAssertTrue(document.beginStroke()); try paint(document, from: .init(x: 20, y: 20), to: .init(x: 40, y: 20)); document.endStroke(cancelled: false)
        try document.duplicateLayer(original)
        let copy = document.activeLayer
        XCTAssertNotEqual(copy, original)
        XCTAssertTrue(document.pixels[copy]?[TileKey(x: 0, y: 0)] === document.pixels[original]?[TileKey(x: 0, y: 0)])
        document.undo(); XCTAssertEqual(document.record.layers.count, 1)
        document.redo(); XCTAssertEqual(document.activeLayer, copy)
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 30, y: 20), to: .init(x: 30, y: 20), radius: 10, color: .black, erasing: true)
        document.endStroke(cancelled: false)
        XCTAssertEqual(try alpha(document, x: 30, y: 20), 0)
        document.record.selectedLayer = original
        XCTAssertGreaterThan(try alpha(document, x: 30, y: 20), 200)
    }

    func testImageImportAndUndoUseSparseTiles() throws {
        let source = try RasterDocument.context(width: 100, height: 50)
        source.setFillColor(UIColor.blue.cgColor); source.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        let image = try XCTUnwrap(source.makeImage())
        let tiles = try RasterDocument.imageTiles(image, width: 512, height: 512)
        XCTAssertEqual(tiles.count, 4)
        let document = RasterDocument(name: "Import", width: 512, height: 512)
        try document.importTiles(tiles, name: "Photo")
        XCTAssertEqual(document.record.layers.count, 2)
        XCTAssertEqual(try alpha(document, x: 256, y: 50), 0)
        XCTAssertGreaterThan(try alpha(document, x: 256, y: 256), 200)
        document.undo(); XCTAssertEqual(document.record.layers.count, 1)
        document.redo(); XCTAssertEqual(document.record.layers.last?.name, "Photo")
    }

    @MainActor func testCanvasTileBlendsWithPaperBeforeDisplay() throws {
        let document = RasterDocument(name: "Paper blend", width: 512, height: 256)
        document.record.backgroundARGB = 0xffff0000
        XCTAssertTrue(document.beginStroke())
        let point = CGPoint(x: 40, y: 40)
        _ = try document.paint(from: point, to: point, radius: 15, color: .blue, erasing: false)
        document.endStroke(cancelled: false)
        document.record.layers[0].blendMode = "MULTIPLY"
        let canvas = CanvasView(document: document)
        canvas.refresh()
        let tiles = canvas.captureFillTiles((document.pixels[document.activeLayer] ?? [:]).keys)
        XCTAssertEqual(try TilePixels(tiles).rgba(40, 40), 0x000000ff)
        document.record.backgroundOpacity = 0.5
        canvas.refresh()
        let translucent = canvas.captureFillTiles((document.pixels[document.activeLayer] ?? [:]).keys)
        let paper = try TilePixels(translucent).rgba(120, 120)
        XCTAssertEqual(Int(paper & 0xff), 128, accuracy: 1)
        XCTAssertEqual(canvas.backgroundColor, UIColor.clear)
    }

    func testBlendModeCompositesAndPersistsWithoutFlattening() throws {
        let document = RasterDocument(name: "Blend", width: 256, height: 256)
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 40, y: 40), to: .init(x: 40, y: 40), radius: 15, color: .red, erasing: false)
        document.endStroke(cancelled: false)
        XCTAssertTrue(document.addLayer()); XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 40, y: 40), to: .init(x: 40, y: 40), radius: 15, color: .blue, erasing: false)
        document.endStroke(cancelled: false)
        document.beginMetadataEdit(); document.record.layers[1].blendMode = "MULTIPLY"; document.endMetadataEdit()
        let color = try XCTUnwrap(document.color(at: .init(x: 40, y: 40)))
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertLessThan(max(r, g, b), 0.1)
        document.undo(); XCTAssertEqual(document.record.layers[1].blendMode, "NORMAL")
        document.redo(); XCTAssertEqual(document.record.layers[1].blendMode, "MULTIPLY")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        try store.save(document.snapshot())
        let restored = try store.load(document.record.id)
        XCTAssertEqual(restored.record.schemaVersion, 4)
        XCTAssertEqual(restored.record.layers[1].blendMode, "MULTIPLY")
        XCTAssertEqual(restored.pixels.count, 2)
    }

    func testVersionOneDocumentsDefaultNewLayerProperties() throws {
        let record = DocumentRecord()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        json["schemaVersion"] = 1
        var layers = try XCTUnwrap(json["layers"] as? [[String: Any]])
        layers[0].removeValue(forKey: "blendMode"); layers[0].removeValue(forKey: "locked"); layers[0].removeValue(forKey: "alphaLocked")
        json["layers"] = layers
        let legacy = try JSONDecoder().decode(DocumentRecord.self, from: JSONSerialization.data(withJSONObject: json))
        try legacy.validate()
        XCTAssertEqual(legacy.layers[0].blendMode, "NORMAL")
        XCTAssertFalse(legacy.layers[0].locked)
        XCTAssertFalse(legacy.layers[0].alphaLocked)
    }

    func testTransparentExportDoesNotAddWhitePaper() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let document = RasterDocument(name: "Transparent", width: 32, height: 32)
        let store = ProjectStore(root: root)
        let url = try store.exportPNG(document.snapshot(), transparent: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
        let context = try RasterDocument.context(width: 32, height: 32)
        RasterDocument.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: 32, height: 32))
        XCTAssertEqual(context.data!.assumingMemoryBound(to: UInt8.self)[3], 0)
    }

    func testSelectionFillCrossesTilesAndUndoRestoresEmptyPixels() throws {
        let document = RasterDocument(name: "Fill", width: 512, height: 256)
        let selection = CanvasSelection(path: CGPath(rect: CGRect(x: 240, y: 20, width: 40, height: 30), transform: nil))
        document.selection = selection
        let tiles = try RasterDocument.floodFill(document.snapshot(), layerID: document.activeLayer, point: .init(x: 250, y: 30), color: .red, tolerance: 0, selection: selection)
        XCTAssertEqual(tiles.count, 2)
        try document.replaceTiles(tiles)
        XCTAssertEqual(try alpha(document, x: 239, y: 30), 0)
        XCTAssertGreaterThan(try alpha(document, x: 260, y: 30), 250)
        document.undo(); XCTAssertEqual(try alpha(document, x: 260, y: 30), 0)
        document.redo(); XCTAssertGreaterThan(try alpha(document, x: 260, y: 30), 250)
    }
    func testMoveSelectionDoesNotMoveUnselectedPaint() throws {
        let document = RasterDocument(name: "Move", width: 512, height: 256)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: .init(x: 20, y: 20), to: .init(x: 30, y: 20))
        try paint(document, from: .init(x: 100, y: 20), to: .init(x: 110, y: 20))
        document.endStroke(cancelled: false)
        document.selection = CanvasSelection(path: CGPath(rect: CGRect(x: 10, y: 10, width: 30, height: 30), transform: nil))
        try document.transformSelection(CGAffineTransform(translationX: 250, y: 0))
        XCTAssertEqual(try alpha(document, x: 25, y: 20), 0)
        XCTAssertGreaterThan(try alpha(document, x: 275, y: 20), 200)
        XCTAssertGreaterThan(try alpha(document, x: 105, y: 20), 200)
        document.undo(); XCTAssertGreaterThan(try alpha(document, x: 25, y: 20), 200)
        XCTAssertEqual(try alpha(document, x: 275, y: 20), 0)
    }
    func testPixelDitherUsesDocumentCoordinatesAtTileBoundary() throws {
        let document = RasterDocument(name: "Pixels", width: 512, height: 256)
        XCTAssertTrue(document.beginStroke())
        try document.paintPixelLine(from: .init(x: 254, y: 20), to: .init(x: 259, y: 20), size: 1, color: .black, dither: true)
        document.endStroke(cancelled: false)
        for x in 254...259 { XCTAssertEqual(try alpha(document, x: x, y: 20), x % 2 == 0 ? 255 : 0) }
    }
    func testRetimeMediaDrawingPreservesSelectionAndExportGaps() throws {
        let document = RasterDocument(name: "Retime", width: 64, height: 64)
        document.enableAnimation()
        let asset = MediaAssetRecord(id: UUID(), name: "Source", kind: "image", durationUs: 2_000_000,
            frameRate: 10, fileExtension: "png")
        document.record.media = MediaTrack(assets: [asset], clips: [MediaClipRecord(assetID: asset.id, name: "Source", durationUs: asset.durationUs)])
        document.record.animation?.fps = 10
        document.record.animation?.frames[0].sourceTimeUs = 0
        try document.addFrame(copy: false, sourceTimeUs: 500_000)
        let drawing = try XCTUnwrap(document.record.animation?.frames.last?.id)
        try document.retimeDrawing(id: drawing, start: 1_000_000, duration: 250_000)
        XCTAssertEqual(document.record.media?.positionUs, 1_000_000)
        let plan = try AnimationRenderPlan(document.snapshot(), smooth: false)
        XCTAssertEqual(plan.samples[0].frame, 0)
        XCTAssertNil(plan.samples[5].frame)
        XCTAssertEqual(plan.samples[12].frame, 1)
        XCTAssertNil(plan.samples[13].frame)
        XCTAssertThrowsError(try document.retimeDrawing(id: drawing, start: 0, duration: 100_000))
        XCTAssertThrowsError(try document.retimeDrawing(id: drawing, start: 1_999_999, duration: 2))
        document.selectTimelineFrame(0)
        XCTAssertEqual(document.record.media?.positionUs, 0)
    }

    func testGIFSourcePersistsAcrossRevisionReplacementAndGalleryCopy() throws {
        let doc = RasterDocument(name: "GIF", width: 64, height: 64)
        doc.enableAnimation()
        XCTAssertTrue(doc.beginStroke())
        try paint(doc, from: .init(x: 10, y: 10), to: .init(x: 20, y: 10))
        doc.endStroke(cancelled: false)
        try doc.addFrame(copy: false)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        let gif = try store.exportGIF(doc.snapshot())
        defer { try? FileManager.default.removeItem(at: gif) }
        let asset = try MediaFrameReader.inspect(gif)
        let clip = MediaClipRecord(assetID: asset.id, name: "clip", durationUs: asset.durationUs)
        doc.record.media = MediaTrack(assets: [asset], clips: [clip])
        doc.record.animation?.frames[0].sourceTimeUs = 0
        try store.save(doc.snapshot())
        let restored = try store.load(doc.record.id)
        let reader = try MediaFrameReader(track: XCTUnwrap(restored.record.media))
        let context = try RasterDocument.context(width: 64, height: 64)
        try reader.draw(time: 0, canvas: doc.bounds, in: context)
        try store.save(restored)
        try store.duplicate(doc.record.id)
        try store.delete(doc.record.id)
        let copy = try XCTUnwrap(store.list().first)
        let reopened = try store.load(copy.id)
        XCTAssertEqual(try reopened.record.media?.plan().durationUs, asset.durationUs)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(reopened.record.media?.assets.first?.source?.url).path))
    }
    func testScaledAnimationFramesRetainAspectAndRoundOddDimensions() throws {
        let doc = RasterDocument(name: "Scaled frames", width: 257, height: 127)
        doc.enableAnimation()
        let plan = try AnimationRenderPlan(doc.snapshot(), smooth: false)
        let sample = try XCTUnwrap(plan.samples.first)
        let image = try plan.image(sample, scale: 0.5)
        XCTAssertEqual(image.width, 129)
        XCTAssertEqual(image.height, 64)
    }
    func testTileFallbackPreservesBlankAndPaintedRows() throws {
        let ctx = try RasterDocument.context(width: 256, height: 256)
        ctx.setFillColor(UIColor.red.withAlphaComponent(0.5).cgColor)
        ctx.fill(CGRect(x: 1, y: 0, width: 3, height: 1))
        let png = try ReplayFiles.rgbaPNG(XCTUnwrap(ctx.makeImage()))
        let decoded = try XCTUnwrap(UIImage(data: png)?.cgImage)
        let copy = try RasterDocument.context(width: 256, height: 256)
        RasterDocument.draw(decoded, in: copy, rect: CGRect(x: 0, y: 0, width: 256, height: 256))
        XCTAssertEqual(Data(bytes: ctx.data!, count: 256*256*4), Data(bytes: copy.data!, count: 256*256*4))
    }

    func testSmallPaintedAnimationLoopsWithoutArchiving() throws {
        let doc = RasterDocument(name: "Playback", width: 256, height: 256)
        doc.enableAnimation()
        XCTAssertTrue(doc.beginStroke())
        try paint(doc, from: .init(x: 10, y: 20), to: .init(x: 20, y: 20))
        doc.endStroke(cancelled: false)
        for _ in 0..<4 { try doc.addFrame(copy: true) }
        for index in 0..<15 {
            doc.selectFrame(index % 5)
            XCTAssertFalse(doc.archivingCel)
            XCTAssertFalse(doc.pixels.isEmpty)
        }
        XCTAssertTrue(doc.coldFrames.isEmpty)
    }

    func testColdCelSavesAndReturnsThroughWorkerSelection() throws {
        let doc = RasterDocument(name: "Cold frames", width: 256, height: 256)
        doc.enableAnimation()
        XCTAssertTrue(doc.beginStroke())
        try paint(doc, from: .init(x: 10, y: 20), to: .init(x: 20, y: 20))
        doc.endStroke(cancelled: false)
        let first = try XCTUnwrap(doc.record.animation?.frames.first?.id)
        var snapshot = doc.snapshot()
        let tiles = try XCTUnwrap(snapshot.frames[first])
        snapshot.coldFrames[first] = try CelStorage.encode(tiles)
        snapshot.frames.removeValue(forKey: first)
        let next = AnimationFrameRecord()
        snapshot.record.animation?.frames.append(next)
        snapshot.record.animation?.selectedIndex = 1
        snapshot.record.layers[0].tiles = []
        snapshot.pixels = [:]
        for _ in 0..<250 { snapshot.record.animation?.frames.append(AnimationFrameRecord()) }
        let working = RasterDocument(snapshot: snapshot)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        try store.save(working.snapshot())
        XCTAssertEqual(try store.load(working.record.id).record.animation?.frames.count, 252)
        let loaded = expectation(description: "Selected cold cel")
        working.selectFrame(0) { loaded.fulfill() }
        wait(for: [loaded], timeout: 5)
        XCTAssertGreaterThan(try alpha(working, x: 15, y: 20), 200)
    }
    func testSharedCelsPersistWithoutLosingHiddenFramePaint() throws {
        let document = RasterDocument(name: "Background", width: 256, height: 256)
        document.enableAnimation()
        try document.addFrame(copy: false)
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: .init(x: 70, y: 20), to: .init(x: 80, y: 20))
        document.endStroke(cancelled: false)
        document.selectFrame(0)
        document.toggleSharedBackground()
        XCTAssertTrue(document.beginStroke())
        try paint(document, from: .init(x: 20, y: 20), to: .init(x: 30, y: 20))
        document.endStroke(cancelled: false)
        document.selectFrame(1)
        XCTAssertGreaterThan(try alpha(document, x: 25, y: 20), 200)
        XCTAssertEqual(try alpha(document, x: 75, y: 20), 0)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        try store.save(document.snapshot())
        let restored = RasterDocument(snapshot: try store.load(document.record.id))
        restored.selectFrame(0)
        restored.toggleSharedBackground()
        restored.selectFrame(1)
        XCTAssertGreaterThan(try alpha(restored, x: 75, y: 20), 200)
        XCTAssertEqual(try alpha(restored, x: 25, y: 20), 0)
    }
    func testAnimationRoundTripAndUndoSelectTheCorrectFrame() throws {
        let document = RasterDocument(name: "Animation", width: 256, height: 256)
        document.enableAnimation()
        XCTAssertTrue(document.beginStroke()); try paint(document, from: .init(x: 20, y: 20), to: .init(x: 30, y: 20)); document.endStroke(cancelled: false)
        try document.addFrame(copy: false)
        XCTAssertEqual(try alpha(document, x: 25, y: 20), 0)
        XCTAssertTrue(document.beginStroke()); try paint(document, from: .init(x: 80, y: 20), to: .init(x: 90, y: 20)); document.endStroke(cancelled: false)
        document.selectFrame(0)
        document.undo()
        XCTAssertEqual(document.record.animation?.selectedIndex, 1)
        XCTAssertEqual(try alpha(document, x: 85, y: 20), 0)
        document.redo(); XCTAssertGreaterThan(try alpha(document, x: 85, y: 20), 200)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        try store.save(document.snapshot())
        let restored = RasterDocument(snapshot: try store.load(document.record.id))
        XCTAssertEqual(restored.record.animation?.frames.count, 2)
        XCTAssertGreaterThan(try alpha(restored, x: 85, y: 20), 200)
        restored.selectFrame(0); XCTAssertGreaterThan(try alpha(restored, x: 25, y: 20), 200)
        XCTAssertEqual(try alpha(restored, x: 85, y: 20), 0)
        let gif = try store.exportGIF(restored.snapshot())
        defer { try? FileManager.default.removeItem(at: gif) }
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
    }
    func testClipSourceMasksWithoutMutatingPaintAndReferenceRestrictsNewStrokes() throws {
        let document = RasterDocument(name: "Clip", width: 256, height: 256)
        let base = document.activeLayer
        XCTAssertTrue(document.beginStroke()); try paint(document, from: .init(x: 20, y: 20), to: .init(x: 30, y: 20)); document.endStroke(cancelled: false)
        XCTAssertTrue(document.addLayer()); XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 10, y: 20), to: .init(x: 100, y: 20), radius: 4, color: .red, erasing: false)
        document.endStroke(cancelled: false)
        document.record.layers[1].clipSource = base
        let snapshot = document.snapshot()
        let clipped = try XCTUnwrap(RasterDocument.layerTile(snapshot, id: document.activeLayer, key: .init(x: 0, y: 0)))
        let pixels = TilePixels([TileKey(x: 0, y: 0): clipped])
        XCTAssertEqual(try pixels.rgba(70, 20) & 255, 0)
        XCTAssertGreaterThan(try pixels.rgba(25, 20) & 255, 200)
        XCTAssertGreaterThan(try alpha(document, x: 70, y: 20), 200)
        document.record.layers[0].reference = true
        document.record.layers[1].clipSource = nil
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 20, y: 50), to: .init(x: 100, y: 50), radius: 4, color: .blue, erasing: false)
        document.endStroke(cancelled: false)
        XCTAssertEqual(try alpha(document, x: 70, y: 50), 0)
        XCTAssertGreaterThan(try alpha(document, x: 70, y: 20), 200)
    }

    func testSmudgeTransportsAlphaInsteadOfDuplicatingPigment() throws {
        let document = RasterDocument(name: "Smudge", width: 256, height: 256)
        XCTAssertTrue(document.beginStroke())
        _ = try document.paint(from: .init(x: 30, y: 30), to: .init(x: 30, y: 30), radius: 5, color: .black, erasing: false)
        document.endStroke(cancelled: false)
        func totalAlpha() throws -> Int {
            let reader = TilePixels(document.pixels[document.activeLayer] ?? [:])
            var sum = 0
            for y in 15...45 { for x in 15...85 { sum += Int(try reader.rgba(x, y) & 255) } }
            return sum
        }
        let before = try totalAlpha()
        XCTAssertTrue(document.beginStroke())
        try document.smudge(from: .init(x: 30, y: 30), to: .init(x: 70, y: 30), radius: 8, strength: 0.8)
        document.endStroke(cancelled: false)
        XCTAssertLessThan(abs(try totalAlpha() - before), 200)
        XCTAssertGreaterThan(try alpha(document, x: 70, y: 30), 50)
        XCTAssertLessThan(try alpha(document, x: 30, y: 30), 255)
        document.undo(); XCTAssertEqual(try totalAlpha(), before)
    }

    private func paint(_ document: RasterDocument, from: CGPoint, to: CGPoint) throws {
        _ = try document.paint(from: from, to: to, radius: 5, color: .black, erasing: false)
    }
    private func alpha(_ document: RasterDocument, x: Int, y: Int) throws -> UInt8 {
        guard let image = document.pixels[document.activeLayer]?[TileKey(x: x / 256, y: y / 256)] else { return 0 }
        // Normalize decoder/native image formats before inspecting RGBA bytes.
        let context = try RasterDocument.context(width: 256, height: 256)
        RasterDocument.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: 256, height: 256))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return bytes[((y % 256) * 256 + x % 256) * 4 + 3]
    }
}
