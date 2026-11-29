import UIKit
import TipStrokeShared

extension EditorController: AppleAdjustmentActions {
    func effectMenu() {
        guard document.activePhoto == nil else { showError(DrawingError.message("Select a paint layer for Blur & bloom.")); return }
        present(sharedControls.effectController(callbacks: self), animated: true)
    }
    func cancelAdjustment() { dismiss(animated: true) }
    func previewEffect(value: RasterEffectSettings) {
        let settings = EffectSettings(kind: Int(value.effect.ordinal), radius: Int(value.radius), angle: value.angle,
                                      centerX: value.centerX, centerY: value.centerY, threshold: value.threshold, intensity: value.intensity)
        dismiss(animated: true) { self.previewEffect(settings, title: "Blur & bloom") }
    }
    private func previewEffect(_ settings: EffectSettings, title: String) {
        viewport.canvas.cancelStroke()
        let revision = document.revision
        let snapshot = document.snapshot(), layer = document.activeLayer, selection = document.selection
        guard let target = snapshot.record.layers.first(where: { $0.id == layer }), target.visible, !target.locked else { showError(DrawingError.message("Select a visible, unlocked paint layer.")); return }
        view.isUserInteractionEnabled = false
        ProjectStore.shared.queue.async {
            let result = Result { try RasterDocument.effectTiles(snapshot, layer: layer, selection: selection, settings: settings) }
            DispatchQueue.main.async {
                self.view.isUserInteractionEnabled = true
                do {
                    guard self.document.revision == revision, self.document.activeLayer == layer else { throw DrawingError.message("The drawing changed. Preview the effect again.") }
                    let tiles = try result.get()
                    var preview = snapshot
                    for (key, image) in tiles { preview.pixels[layer, default: [:]][key] = image }
                    self.viewport.canvas.previewSnapshot = preview; self.viewport.canvas.refresh()
                    let alert = UIAlertController(title: title, message: "Apply this preview to the active layer?", preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in self.viewport.canvas.previewSnapshot = nil; self.viewport.canvas.refresh() })
                    alert.addAction(UIAlertAction(title: "Apply", style: .default) { _ in
                        self.viewport.canvas.previewSnapshot = nil
                        do {
                            guard self.document.revision == revision, self.document.activeLayer == layer else { throw DrawingError.message("The drawing changed. Preview the effect again.") }
                            try self.document.replacePreparedTiles(tiles); self.changed()
                        } catch { self.viewport.canvas.refresh(); self.showError(error) }
                    })
                    self.present(alert, animated: true)
                } catch { self.showError(error) }
            }
        }
    }
}
