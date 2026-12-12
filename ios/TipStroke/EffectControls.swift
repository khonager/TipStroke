import UIKit
import TipStrokeCore

final class LiveEffectSession {
    let snapshot: DocumentSnapshot
    let layer: LayerRecord
    let revision: UInt64
    let selection: CanvasSelection?
    let work = OperationQueue()
    var controls: UIViewController?
    private var source: CGImage?
    init(_ document: RasterDocument, layer: LayerRecord) {
        snapshot = document.snapshot(); self.layer = layer
        revision = document.revision; selection = document.selection
        work.maxConcurrentOperationCount = 1
        work.qualityOfService = .userInitiated
    }
    func preview(_ settings: RasterEffectSettings) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: snapshot.record.width, height: snapshot.record.height)
        let scale = min(1, 448 / max(bounds.width, bounds.height))
        let width = Int(ceil(bounds.width * scale)), height = Int(ceil(bounds.height * scale))
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        if source == nil {
            let context = try RasterDocument.context(width: width, height: height)
            context.scaleBy(x: frame.width / bounds.width, y: frame.height / bounds.height)
            var raw = layer
            raw.clipSource = nil; raw.blendMode = "NORMAL"; raw.opacity = 1
            var onlySource = snapshot
            onlySource.record.layers = [raw]
            try RasterDocument.composite(onlySource, in: context, visible: bounds, drawingGap: false)
            source = context.makeImage()
        }
        guard let source else { throw DrawingError.message("Could not read the layer for preview.") }
        let context = try RasterDocument.context(width: width, height: height)
        RasterDocument.draw(source, in: context, rect: frame)
        let scaled = RasterEffectSettings(effect: settings.effect, radius: max(1, Int32((CGFloat(settings.radius) * scale).rounded())),
            angle: settings.angle, centerX: settings.centerX, centerY: settings.centerY,
            threshold: settings.threshold, intensity: settings.intensity)
        let filtered = try RasterDocument.filter(context, settings: scaled, documentWidth: width, documentHeight: height)
        guard let selection else { return filtered }
        let masked = try RasterDocument.context(width: width, height: height)
        masked.scaleBy(x: frame.width / bounds.width, y: frame.height / bounds.height)
        RasterDocument.draw(source, in: masked, rect: bounds)
        selection.clip(masked, bounds: bounds)
        masked.setBlendMode(.copy)
        RasterDocument.draw(filtered, in: masked, rect: bounds)
        guard let image = masked.makeImage() else { throw DrawingError.message("Could not display the selection.") }
        return image
    }
}

extension RasterDocument {
    func installFilteredImage(_ tiles: [TileKey: CGImage], original: LayerRecord) throws {
        guard let index = record.layers.firstIndex(where: { $0.id == original.id }),
              record.layers.count < 32, residentTileCount + tiles.count <= Self.maximumTiles,
              tiles.count * Self.tileBytes + 256 <= Self.historyBudget else {
            throw DrawingError.message("A free layer and enough painting memory are needed to keep the original image.")
        }
        var copy = original
        copy.id = UUID(); copy.name += " · filtered"; copy.photo = nil; copy.tiles = []
        beginMetadataEdit()
        if var animation = record.animation, !animation.sharedLayerIDs.contains(original.id) {
            if record.layers.contains(where: { $0.clipSource == original.id }) {
                record.layers[index].photo?.coverageOnly = true
            } else {
                record.layers[index].photoCelActive = false
            }
            record.capturePhotoCels(&animation)
            record.animation = animation
        } else {
            if var animation = record.animation {
                animation.backgroundLayers = animation.sharedLayerIDs.union([copy.id])
                record.animation = animation
            }
            record.layers[index].visible = false
            for i in record.layers.indices where record.layers[i].clipSource == original.id {
                record.layers[i].clipSource = copy.id
            }
        }
        record.layers.insert(copy, at: index + 1)
        pixels[copy.id] = tiles; record.selectedLayer = copy.id
        endMetadataEdit()
    }
}
