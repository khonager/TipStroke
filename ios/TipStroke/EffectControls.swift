import UIKit
import TipStrokeShared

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

extension EditorController: AppleAdjustmentActions {
    func effectMenu() {
        finishCanvasInteraction()
        guard let layer = document.record.layers.first(where: { $0.id == document.activeLayer }),
              layer.photoCelActive, layer.photo?.coverageOnly != true, layer.visible, !layer.locked else { showError(DrawingError.message("Select a visible, unlocked layer.")); return }
        (timelinePanel?.topViewController as? TimelineController)?.pausePlayback()
        let session = LiveEffectSession(document, layer: layer)
        effectSession = session
        let bar = sharedControls.effectController(callbacks: self)
        session.controls = bar
        addChild(bar)
        bar.view.frame = view.bounds; bar.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        bar.view.backgroundColor = .clear
        view.addSubview(bar.view)
        bar.didMove(toParent: self)
    }
    private func closeEffect(_ session: LiveEffectSession) {
        session.work.cancelAllOperations()
        session.controls?.willMove(toParent: nil)
        session.controls?.view.removeFromSuperview()
        session.controls?.removeFromParent()
        effectSession = nil
        viewport.canvas.setEffectImage(nil)
        viewport.canvas.previewSnapshot = nil
        viewport.canvas.refresh()
    }
    func cancelAdjustment() {
        if let session = effectSession { closeEffect(session) }
        else { dismiss(animated: false) }
    }
    func previewEffect(value: RasterEffectSettings, finished: @escaping (String?) -> Void) {
        guard let session = effectSession else { finished("The effect was closed."); return }
        session.work.addOperation {
            let result = Result { try session.preview(value) }
            DispatchQueue.main.async {
                guard self.effectSession === session, self.document.revision == session.revision,
                      self.document.activeLayer == session.layer.id else { finished("The drawing changed. Reopen the effect."); return }
                do {
                    let image = try result.get()
                    let layers = session.snapshot.record.layers
                    if layers.filter({ $0.visible && $0.photoCelActive }).count == 1 && session.layer.clipSource == nil &&
                        session.layer.blendMode == "NORMAL" && session.snapshot.record.media == nil && session.snapshot.record.animation?.onionSkin != true {
                        self.viewport.canvas.setEffectImage(image, opacity: Float(session.layer.opacity))
                    } else {
                        var preview = session.snapshot
                        let id = session.layer.id
                        let index = layers.firstIndex { $0.id == id }!
                        let scale = CGAffineTransform(scaleX: CGFloat(preview.record.width) / CGFloat(image.width),
                                                      y: CGFloat(preview.record.height) / CGFloat(image.height))
                        var filtered = layers[index]
                        filtered.photo = PhotoLayerRecord(width: image.width, height: image.height,
                            transform: scale, source: PhotoSource(preview: image))
                        if let animation = preview.record.animation, !animation.sharedLayerIDs.contains(id),
                           layers[index].photo != nil, layers.contains(where: { $0.clipSource == id }) {
                            preview.record.layers[index].photo?.coverageOnly = true
                            filtered.id = UUID()
                            preview.record.layers.insert(filtered, at: index + 1)
                        } else {
                            preview.record.layers[index] = filtered
                        }
                        preview.pixels[filtered.id] = [:]
                        self.viewport.canvas.previewSnapshot = preview
                        self.viewport.canvas.refresh()
                    }
                    finished(nil)
                } catch { finished(error.localizedDescription) }
            }
        }
    }
    func applyEffect(value: RasterEffectSettings, finished: @escaping (String?) -> Void) {
        guard let session = effectSession else { finished("The effect was closed."); return }
        let job = BlockOperation()
        job.addExecutionBlock { [weak job] in
            let result = Result { try RasterDocument.effectTiles(session.snapshot, layer: session.layer.id,
                selection: session.selection, settings: value, cancelled: { job?.isCancelled != false }) }
            DispatchQueue.main.async {
                guard self.effectSession === session, self.document.revision == session.revision,
                    self.document.activeLayer == session.layer.id else { finished("The drawing changed. Reopen the effect."); return }
                do {
                    let tiles = try result.get()
                    if session.layer.photo == nil { try self.document.replacePreparedTiles(tiles) }
                    else { try self.document.installFilteredImage(tiles, original: session.layer) }
                    finished(nil)
                    self.closeEffect(session); self.changed()
                } catch { finished(error.localizedDescription) }
            }
        }
        session.work.addOperation(job)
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
