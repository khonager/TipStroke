import UIKit
import TipStrokeShared

final class LiveEffectSession {
    let snapshot: DocumentSnapshot
    let layer: UUID
    let revision: UInt64
    let selection: CanvasSelection?
    var tiles: [TileKey: CGImage]?
    init(_ document: RasterDocument) {
        snapshot = document.snapshot(); layer = document.activeLayer
        revision = document.revision; selection = document.selection
    }
}

extension EditorController: AppleAdjustmentActions {
    func effectMenu() {
        finishCanvasInteraction()
        guard document.activePhoto == nil,
              let layer = document.record.layers.first(where: { $0.id == document.activeLayer }),
              layer.visible, !layer.locked else { showError(DrawingError.message("Select a visible, unlocked paint layer.")); return }
        (timelinePanel?.topViewController as? TimelineController)?.pausePlayback()
        effectSession = LiveEffectSession(document)
        let bar = sharedControls.effectController(callbacks: self)
        bar.modalPresentationStyle = .overFullScreen
        present(bar, animated: false)
    }
    func cancelAdjustment() {
        if effectSession != nil {
            effectSession = nil
            viewport.canvas.previewSnapshot = nil
            viewport.canvas.refresh()
        }
        dismiss(animated: false)
    }
    func previewEffect(value: RasterEffectSettings, finished: @escaping (String?) -> Void) {
        guard let session = effectSession else { finished("The effect was closed."); return }
        let settings = EffectSettings(kind: Int(value.effect.ordinal), radius: Int(value.radius), angle: value.angle,
                                      centerX: value.centerX, centerY: value.centerY, threshold: value.threshold, intensity: value.intensity)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try RasterDocument.effectTiles(session.snapshot, layer: session.layer, selection: session.selection, settings: settings) }
            DispatchQueue.main.async {
                guard self.effectSession === session, self.document.revision == session.revision, self.document.activeLayer == session.layer else {
                    finished("The drawing changed. Reopen the effect."); return
                }
                do {
                    let tiles = try result.get()
                    var preview = session.snapshot
                    for (key, image) in tiles { preview.pixels[session.layer, default: [:]][key] = image }
                    session.tiles = tiles
                    self.viewport.canvas.previewSnapshot = preview; self.viewport.canvas.refresh()
                    finished(nil)
                } catch { session.tiles = nil; finished(error.localizedDescription) }
            }
        }
    }
    func applyEffect() {
        guard let session = effectSession, let tiles = session.tiles,
              document.revision == session.revision, document.activeLayer == session.layer else { cancelAdjustment(); return }
        effectSession = nil
        viewport.canvas.previewSnapshot = nil
        dismiss(animated: false) {
            do { try self.document.replacePreparedTiles(tiles); self.changed() }
            catch { self.viewport.canvas.refresh(); self.showError(error) }
        }
    }
}
