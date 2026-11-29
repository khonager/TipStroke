import UIKit
import TipStrokeShared

struct EffectSettings {
    var kind = 0
    var radius = 8
    var angle: Float = 0
    var centerX: Float = 0.5
    var centerY: Float = 0.5
    var threshold: Float = 0.7
    var intensity: Float = 1
}

extension RasterDocument {
    // TilePixels reads premultiplied RGBA; core effects take straight ARGB.
    static func argb(_ rgba: UInt32) -> Int32 {
        let a = rgba & 255
        guard a > 0 else { return 0 }
        let r = min(255, ((rgba >> 24) & 255) * 255 / a)
        let g = min(255, ((rgba >> 16) & 255) * 255 / a)
        let b = min(255, ((rgba >> 8) & 255) * 255 / a)
        return Int32(bitPattern: a << 24 | r << 16 | g << 8 | b)
    }
    static func writeARGB(_ value: Int32, to bytes: UnsafeMutablePointer<UInt8>, index: Int) {
        let c = UInt32(bitPattern: value), a = c >> 24
        bytes[index * 4] = UInt8(((c >> 16) & 255) * a / 255)
        bytes[index * 4 + 1] = UInt8(((c >> 8) & 255) * a / 255)
        bytes[index * 4 + 2] = UInt8((c & 255) * a / 255)
        bytes[index * 4 + 3] = UInt8(a)
    }
    static func filter(_ context: CGContext, settings: RasterEffectSettings, x: Int = 0, y: Int = 0,
                       documentWidth: Int, documentHeight: Int) throws -> CGImage {
        guard let bytes = context.data else { throw DrawingError.message("Could not read effect pixels.") }
        let count = context.bytesPerRow * context.height
        let data = Data(bytesNoCopy: bytes, count: count, deallocator: .none)
        let filtered = AppleEffectPixels().filter(data: data, width: Int32(context.width), height: Int32(context.height),
            settings: settings, originX: Int32(x), originY: Int32(y), documentWidth: Int32(documentWidth), documentHeight: Int32(documentHeight))
        filtered.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: count)
        guard let image = context.makeImage() else { throw DrawingError.message("Could not display the effect.") }
        return image
    }
    static func effectTiles(_ snapshot: DocumentSnapshot, layer: UUID, selection: CanvasSelection?, settings: EffectSettings) throws -> [TileKey: CGImage] {
        try effectTiles(snapshot, layer: layer, selection: selection, settings: settings.shared, cancelled: { false })
    }

    static func effectTiles(_ snapshot: DocumentSnapshot, layer: UUID, selection: CanvasSelection?,
                            settings: RasterEffectSettings, cancelled: () -> Bool) throws -> [TileKey: CGImage] {
        let width = snapshot.record.width, height = snapshot.record.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let halo = Int(settings.radius) + 2, side = 256 + 2 * halo
        var source = snapshot.pixels[layer] ?? [:]
        let photo = snapshot.record.layers.first { $0.id == layer }?.photo
        if let photo {
            let masks = source
            source = [:]
            let keys = TileKey.intersecting(photo.bounds, width: width, height: height)
            guard keys.count < historyBudget / tileBytes else { throw DrawingError.message("The image exceeds the filtered layer budget.") }
            let detail = try photo.source?.exportImage(for: photo.bounds)
            for key in keys {
                if cancelled() { throw CancellationError() }
                source[key] = try photo.tile(key, masks: masks, image: detail)
            }
        }
        let keys = Set(source.keys.flatMap {
            TileKey.intersecting($0.rect.insetBy(dx: -CGFloat(halo), dy: -CGFloat(halo)), width: width, height: height)
        }).filter { selection == nil || selection!.inverted || selection!.path.boundingBoxOfPath.intersects($0.rect) }
        guard keys.count <= historyBudget / tileBytes / (photo == nil ? 2 : 1) else {
            throw DrawingError.message("This effect exceeds the undo budget. Select a smaller area.")
        }
        var output: [TileKey: CGImage] = photo == nil ? [:] : source
        for key in keys {
            if cancelled() { throw CancellationError() }
            try autoreleasepool {
                let patch = key.rect.insetBy(dx: -CGFloat(halo), dy: -CGFloat(halo))
                let input = try context(width: side, height: side)
                input.translateBy(x: -patch.minX, y: -patch.minY)
                input.clip(to: bounds)
                for neighbor in TileKey.intersecting(patch, width: width, height: height) {
                    if let image = source[neighbor] { draw(image, in: input, rect: neighbor.rect) }
                }
                let filtered = try filter(input, settings: settings, x: Int(patch.minX), y: Int(patch.minY),
                                          documentWidth: width, documentHeight: height)
                let tile = try context(width: 256, height: 256)
                tile.translateBy(x: -key.rect.minX, y: -key.rect.minY)
                tile.clip(to: bounds)
                if let selection {
                    if let image = source[key] { draw(image, in: tile, rect: key.rect) }
                    selection.clip(tile, bounds: bounds)
                }
                tile.setBlendMode(.copy)
                draw(filtered, in: tile, rect: patch)
                let bytes = tile.data!.assumingMemoryBound(to: UInt8.self)
                if source[key] != nil || (0..<65536).contains(where: { bytes[$0 * 4 + 3] != 0 }) {
                    guard let image = tile.makeImage() else { throw DrawingError.message("Could not prepare effect tiles.") }
                    output[key] = image
                }
            }
        }
        return output
    }
}

extension EffectSettings {
    var shared: RasterEffectSettings {
        RasterEffectSettings(effect: [RasterEffect.gaussian, .motion, .perspective, .bloom][kind], radius: Int32(radius), angle: angle,
                             centerX: centerX, centerY: centerY, threshold: threshold, intensity: intensity)
    }
}
