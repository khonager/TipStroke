import UIKit

struct PhotoMotionSample {
    let time: TimeInterval
    let translation: CGPoint
    let scale: CGFloat
    let angle: CGFloat

    var matrix: CGAffineTransform {
        CGAffineTransform(translationX: translation.x, y: translation.y).rotated(by: angle).scaledBy(x: scale, y: scale)
    }
    func toward(_ b: Self, fraction f: CGFloat) -> Self {
        Self(time: time + (b.time-time) * Double(f), translation: CGPoint(x: translation.x + (b.translation.x-translation.x)*f,
            y: translation.y + (b.translation.y-translation.y)*f), scale: scale + (b.scale-scale)*f, angle: angle + (b.angle-angle)*f)
    }
}

extension RasterDocument {
    func recordPhotoMotion(_ samples: [PhotoMotionSample], through endIndex: Int, realTime: Bool) throws {
        guard var a = record.animation, let photo = activePhoto, let first = samples.first, let last = samples.last,
              let layer = record.layers.first(where: { $0.id == activeLayer }), !layer.locked, layer.visible,
              a.frames.indices.contains(endIndex), endIndex > a.selectedIndex else {
            throw DrawingError.message("Select an unlocked photo and at least two frames.")
        }
        let start = a.selectedIndex, span = last.time - first.time
        var j = 0
        a.backgroundLayers?.remove(activeLayer)
        for i in start...endIndex {
            let time = first.time + (realTime ? Double(i - start) / Double(a.fps) : span * Double(i-start) / Double(endIndex-start))
            while j + 1 < samples.count && samples[j+1].time <= time { j += 1 }
            let next = samples[min(j+1, samples.count-1)]
            let fraction = max(0, min(1, (time-samples[j].time)/max(.ulpOfOne, next.time-samples[j].time)))
            var moved = photo
            moved.transform = photo.transform.concatenating(samples[j].toward(next, fraction: CGFloat(fraction)).matrix)
            try moved.validate()
            var cels = a.frames[i].photoCels ?? [:]
            cels[activeLayer.uuidString] = PhotoCelRecord(photo: moved); a.frames[i].photoCels = cels
        }
        beginMetadataEdit()
        record.animation = a; installPhotoCels(a); endMetadataEdit()
    }
}
