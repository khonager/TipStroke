import UIKit
import TipStrokeCore

extension RasterDocument {
    func colorizeOutput() -> UUID? {
        if record.layers.first(where: { $0.id == activeLayer })?.colorizeMask != nil { return activeLayer }
        return record.layers.first { layer in
            guard let text = layer.colorizeMask, let recipe = try? NativeColorizeRecipe.companion.decode(text: text) else { return false }
            return recipe.lineArtId == activeLayer.uuidString || recipe.hintsId == activeLayer.uuidString
        }?.id
    }
    func colorizeRecipe(_ output: UUID) throws -> NativeColorizeRecipe {
        guard let text = record.layers.first(where: { $0.id == output })?.colorizeMask else { throw DrawingError.message("Select a colorize output or its input layers.") }
        let recipe = try NativeColorizeRecipe.companion.decode(text: text)
        guard record.layers.contains(where: { $0.id.uuidString == recipe.lineArtId }), record.layers.contains(where: { $0.id.uuidString == recipe.hintsId }) else {
            throw DrawingError.message("A colorize input layer is missing. The existing output has been preserved.")
        }
        return recipe
    }
    func createColorizeMask() throws -> UUID {
        guard record.animation == nil, activePhoto == nil, record.layers.count <= 30,
              let index = record.layers.firstIndex(where: { $0.id == activeLayer }), record.layers[index].visible else {
            throw DrawingError.message("Colorize requires a visible line-art layer in a still drawing and two free layer slots.")
        }
        var output = LayerRecord(), hints = LayerRecord()
        output.name = "Colorize mask"; hints.name = "Colorize hints"
        output.colorizeMask = NativeColorizeRecipe(lineArtId: activeLayer.uuidString, hintsId: hints.id.uuidString, gap: 1, threshold: 0.2).encode()
        beginMetadataEdit()
        record.layers.insert(hints, at: index + 1); record.layers.insert(output, at: index)
        record.selectedLayer = hints.id; endMetadataEdit()
        return output.id
    }
    func applyColorize(_ tiles: [TileKey: CGImage], output: UUID, recipe: NativeColorizeRecipe) throws {
        guard record.animation == nil, let index = record.layers.firstIndex(where: { $0.id == output }), !record.layers[index].locked,
              let hints = record.layers.firstIndex(where: { $0.id.uuidString == recipe.hintsId }) else { throw DrawingError.message("The colorize output is unavailable or locked.") }
        _ = try colorizeRecipe(output)
        let oldCount = pixels[output]?.count ?? 0
        guard (tiles.count + oldCount) * Self.tileBytes + 256 <= Self.historyBudget,
              residentTileCount - oldCount + tiles.count <= Self.maximumTiles else { throw DrawingError.message("The generated color exceeds the undo or painting budget.") }
        beginMetadataEdit()
        pixels[output] = tiles
        record.layers[index].colorizeMask = recipe.encode(); record.layers[index].visible = true
        record.layers[hints].visible = false; record.selectedLayer = output
        endMetadataEdit(force: true)
    }
    static func colorizeTiles(_ snapshot: DocumentSnapshot, recipe: NativeColorizeRecipe) throws -> [TileKey: CGImage] {
        guard let lineID = UUID(uuidString: recipe.lineArtId), let hintsID = UUID(uuidString: recipe.hintsId) else { throw DrawingError.message("Invalid colorize inputs.") }
        let width = snapshot.record.width, height = snapshot.record.height
        let step = (max(width, height) + 1023) / 1024
        let w = (width + step - 1) / step, h = (height + step - 1) / step
        var ink = [UInt8](repeating: 0, count: w * h), hints = [Int32](repeating: 0, count: w * h)
        for (id, isInk) in [(lineID, true), (hintsID, false)] {
            for (key, image) in snapshot.pixels[id] ?? [:] {
                let context = try Self.context(width: 256, height: 256)
                Self.draw(image, in: context, rect: CGRect(x: 0, y: 0, width: 256, height: 256))
                let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
                for y in 0..<min(256, height - key.y * 256) { for x in 0..<min(256, width - key.x * 256) {
                    let p = (y * 256 + x) * 4, a = Int(bytes[p + 3])
                    let index = ((key.y * 256 + y) / step) * w + (key.x * 256 + x) / step
                    if isInk {
                        let light = (Int(bytes[p]) * 54 + Int(bytes[p + 1]) * 183 + Int(bytes[p + 2]) * 19) / 256
                        ink[index] = max(ink[index], UInt8(max(0, a - light)))
                    } else if a > Int(UInt32(bitPattern: hints[index]) >> 24) {
                        hints[index] = argb(UInt32(bytes[p]) << 24 | UInt32(bytes[p + 1]) << 16 | UInt32(bytes[p + 2]) << 8 | UInt32(a))
                    }
                } }
            }
        }
        let sharedInk = KotlinByteArray(size: Int32(w * h)), sharedHints = KotlinIntArray(size: Int32(w * h))
        for i in ink.indices { sharedInk.set(index: Int32(i), value: Int8(bitPattern: ink[i])); sharedHints.set(index: Int32(i), value: hints[i]) }
        let labels = try NativeRasterEffects().colorize(width: Int32(w), height: Int32(h), ink: sharedInk, hints: sharedHints, gap: recipe.gap, threshold: recipe.threshold)
        var output: [TileKey: CGImage] = [:]
        for key in TileKey.intersecting(CGRect(x: 0, y: 0, width: width, height: height), width: width, height: height) {
            let context = try Self.context(width: 256, height: 256), bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            var nonempty = false
            for y in 0..<min(256, height - key.y * 256) { for x in 0..<min(256, width - key.x * 256) {
                let value = labels.get(index: Int32(((key.y * 256 + y) / step) * w + (key.x * 256 + x) / step))
                nonempty = nonempty || value != 0; writeARGB(value, to: bytes, index: y * 256 + x)
            } }
            if nonempty {
                guard output.count < 64 else { throw DrawingError.message("Colorize exceeds the undo budget. Use a smaller drawing or transparent hints to leave regions empty.") }
                guard let image = context.makeImage() else { throw DrawingError.message("Could not generate color tiles.") }
                output[key] = image
            }
        }
        return output
    }
}
