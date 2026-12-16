import UIKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import TipStrokeCore

/// A private hard link pins the original bytes across atomic saves, undo, and gallery duplication.
final class LocalMediaFile {
    let url: URL
    init(_ input: URL) throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(input.pathExtension)
        do { try FileManager.default.linkItem(at: input, to: url) }
        catch { try FileManager.default.copyItem(at: input, to: url) }
    }
    deinit {
        let file = url
        DispatchQueue.global(qos: .utility).async { try? FileManager.default.removeItem(at: file) }
    }
}

struct MediaAssetRecord: Codable, Equatable {
    let id: UUID
    let name: String
    let kind: String
    let durationUs: Int64
    let frameRate: Double
    let fileExtension: String
    var source: LocalMediaFile?
    enum CodingKeys: String, CodingKey { case id, name, kind, durationUs, frameRate, fileExtension }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.durationUs == b.durationUs && a.kind == b.kind }
    var filename: String { id.uuidString + "." + fileExtension }
}

struct MediaPoseKey: Codable, Equatable {
    var timeUs: Int64
    var x: Float = 0, y: Float = 0, scale: Float = 1, rotation: Float = 0, opacity: Float = 1
    var easing = "LINEAR"
}
struct MediaClipRecord: Codable, Equatable {
    var id = UUID()
    var assetID: UUID
    var name: String
    var sourceInUs: Int64 = 0
    var durationUs: Int64
    var transitionUs: Int64 = 0
    var keyframes: [MediaPoseKey] = []
}
struct MediaTrack: Codable, Equatable {
    var editID = UUID()
    var assets: [MediaAssetRecord]
    var clips: [MediaClipRecord]
    var positionUs: Int64 = 0
    func plan() throws -> NativeVideoPlan {
        guard assets.count <= 1000, Set(assets.map(\.id)).count == assets.count,
              assets.allSatisfy({ ["gif", "video", "image"].contains($0.kind) && (1...86_400_000_000).contains($0.durationUs) &&
                $0.frameRate.isFinite && $0.frameRate > 0 && $0.fileExtension.range(of: "^[a-z0-9]{1,10}$", options: .regularExpression) != nil }),
              clips.allSatisfy({ c in assets.contains { $0.id == c.assetID && c.sourceInUs >= 0 && c.durationUs > 0 && c.sourceInUs <= $0.durationUs - c.durationUs } })
        else { throw DrawingError.message("Invalid media track.") }
        let json = try JSONEncoder().encode(clips)
        return try NativeVideoPlan.companion.decode(json: String(decoding: json, as: UTF8.self))
    }
    mutating func normalizeTransitions() {
        for i in clips.indices {
            clips[i].transitionUs = i == 0 ? 0 : min(clips[i].transitionUs, clips[i].durationUs / 2, clips[i-1].durationUs / 2)
        }
    }
}

/// Worker-confined decoders. At most the two overlapping clips are sampled at one time.
final class MediaFrameReader {
    private let track: MediaTrack
    let plan: NativeVideoPlan
    private enum Decoder {
        case movie(AVAssetImageGenerator)
        case gif(CGImageSource, [Int64])
        case still(CGImage)
    }
    private var decoders: [UUID: Decoder] = [:]
    init(track: MediaTrack) throws { self.track = track; plan = try track.plan() }

    static func inspect(_ input: URL) throws -> MediaAssetRecord {
        guard let size = try input.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= 512 * 1024 * 1024 else {
            throw DrawingError.message("Import a media file up to 512 MiB.")
        }
        let file = try LocalMediaFile(input)
        let ext = input.pathExtension.lowercased()
        let name = String(input.deletingPathExtension().lastPathComponent.prefix(100))
        if let gif = CGImageSourceCreateWithURL(file.url as CFURL, nil), CGImageSourceGetType(gif) as String? == UTType.gif.identifier {
            let ends = try gifEnds(gif)
            return MediaAssetRecord(id: UUID(), name: name, kind: "gif", durationUs: ends.last!,
                frameRate: min(120, Double(ends.count) * 1_000_000 / Double(ends.last!)), fileExtension: "gif", source: file)
        }
        if let image = CGImageSourceCreateWithURL(file.url as CFURL, nil), CGImageSourceGetCount(image) > 0 {
            return MediaAssetRecord(id: UUID(), name: name, kind: "image", durationUs: 5_000_000,
                frameRate: 30, fileExtension: ext, source: file)
        }
        let asset = AVURLAsset(url: file.url)
        guard let video = asset.tracks(withMediaType: .video).first, asset.duration.seconds.isFinite,
              asset.duration.seconds > 0, asset.duration.seconds <= 86400,
              ext.range(of: "^[a-z0-9]{1,10}$", options: .regularExpression) != nil else { throw DrawingError.message("Choose a readable movie or animated GIF.") }
        return MediaAssetRecord(id: UUID(), name: name, kind: "video", durationUs: max(1, Int64(asset.duration.seconds * 1_000_000)),
            frameRate: max(1, min(120, Double(video.nominalFrameRate))), fileExtension: ext, source: file)
    }

    private static func gifEnds(_ source: CGImageSource) throws -> [Int64] {
        let count = CGImageSourceGetCount(source)
        guard (1...36000).contains(count) else { throw DrawingError.message("Unsupported GIF frame count.") }
        var end: Int64 = 0
        return try (0..<count).map {
            let props = CGImageSourceCopyPropertiesAtIndex(source, $0, nil) as? [CFString: Any]
            let timing = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (timing?[kCGImagePropertyGIFUnclampedDelayTime] ?? timing?[kCGImagePropertyGIFDelayTime]) as? Double ?? 0.1
            guard delay.isFinite, delay >= 0, delay <= 86400 else { throw DrawingError.message("Invalid GIF timing.") }
            end += max(10_000, Int64(delay * 1_000_000))
            guard end <= 86_400_000_000 else { throw DrawingError.message("The GIF exceeds 24 hours.") }
            return end
        }
    }

    private func image(_ id: UUID, time: Int64, size: CGSize) throws -> CGImage {
        guard let asset = track.assets.first(where: { $0.id == id }), let url = asset.source?.url else { throw DrawingError.message("Missing source media.") }
        if decoders[id] == nil {
            if decoders.count >= 2 { decoders.removeAll() }
            if asset.kind == "gif" {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw DrawingError.message("Cannot read GIF.") }
                decoders[id] = .gif(source, try Self.gifEnds(source))
            } else if asset.kind == "image" {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height)
                      ] as CFDictionary) else { throw DrawingError.message("Could not decode the still image.") }
                decoders[id] = .still(image)
            } else {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
                decoders[id] = .movie(generator)
            }
        }
        switch decoders[id]! {
        case .still(let image): return image
        case .movie(let generator):
            generator.maximumSize = size
            return try generator.copyCGImage(at: CMTime(value: time, timescale: 1_000_000), actualTime: nil)
        case .gif(let source, let ends):
            var low = 0, high = ends.count
            while low < high { let middle = (low + high) / 2; if ends[middle] <= time { low = middle + 1 } else { high = middle } }
            guard let result = CGImageSourceCreateThumbnailAtIndex(source, min(low, ends.count - 1), [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(size.width, size.height)
            ] as CFDictionary) else { throw DrawingError.message("Could not decode GIF frame.") }
            return result
        }
    }

    func draw(time: Int64, canvas: CGRect, in context: CGContext) throws {
        let samples = plan.samples(timeUs: time)
        if samples.count > 1 { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        defer { if samples.count > 1 { context.endTransparencyLayer() } }
        for (i, sample) in samples.enumerated() {
            guard let id = UUID(uuidString: sample.assetId) else { throw DrawingError.message("Invalid clip asset.") }
            let image = try image(id, time: sample.sourceUs, size: canvas.size)
            let pose = sample.pose
            let scale = min(canvas.width / CGFloat(image.width), canvas.height / CGFloat(image.height)) * CGFloat(pose.scale)
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.saveGState()
            if i == 1 { context.setBlendMode(.plusLighter) }
            context.setAlpha(CGFloat(pose.opacity * sample.weight))
            context.translateBy(x: canvas.midX + canvas.width * CGFloat(pose.x), y: canvas.midY + canvas.height * CGFloat(pose.y))
            context.rotate(by: CGFloat(pose.rotation) * .pi / 180)
            RasterDocument.draw(image, in: context, rect: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
            context.restoreGState()
        }
    }
}

/// Keeps a single decode in flight while scrubbing. A newer request replaces the pending one.
final class MediaBackdrop {
    let layer = CALayer()
    private(set) var image: CGImage?
    private let queue = DispatchQueue(label: "dev.tipstroke.media-preview", qos: .userInitiated)
    private var decoder: MediaFrameReader?
    private var decodedTrack: UUID?
    private var requested: (UUID, Int64, CGSize)?
    private var pending: (MediaTrack, CGSize)?
    private var busy = false
    var onFrame: (() -> Void)?
    var onError: ((Error) -> Void)?
    init() { layer.zPosition = -1; layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()] }
    func update(_ track: MediaTrack?, bounds: CGRect) {
        layer.frame = bounds
        guard let track else {
            if requested != nil { requested = nil; pending = nil; image = nil; layer.contents = nil; queue.async { self.decoder = nil; self.decodedTrack = nil } }
            return
        }
        let ratio = min(1, 1280 / max(bounds.width, bounds.height, 1))
        let size = CGSize(width: max(1, (bounds.width * ratio).rounded()), height: max(1, (bounds.height * ratio).rounded()))
        let key = (track.editID, track.positionUs, size)
        if let requested, requested == key { return }
        requested = key; pending = (track, size)
        start()
    }
    private func start() {
        guard !busy, let (track, size) = pending else { return }
        busy = true; pending = nil
        queue.async {
            let result = Result { () throws -> CGImage in
                if self.decodedTrack != track.editID {
                    self.decoder = try MediaFrameReader(track: track)
                    self.decodedTrack = track.editID
                }
                let output = try RasterDocument.context(width: Int(size.width), height: Int(size.height))
                try self.decoder?.draw(time: track.positionUs, canvas: CGRect(origin: .zero, size: size), in: output)
                guard let image = output.makeImage() else { throw DrawingError.message("Could not prepare media preview.") }
                return image
            }
            DispatchQueue.main.async {
                self.busy = false
                if let key = self.requested, key.0 == track.editID && (key.1 == track.positionUs || self.pending != nil) {
                    switch result {
                    case .success(let image): self.image = image; self.layer.contents = image; self.onFrame?()
                    case .failure(let error): if self.pending == nil { self.onError?(error) }
                    }
                }
                self.start()
            }
        }
    }
}

extension AnimationRecord {
    func coverageIndex(at time: Int64) -> Int? {
        var index: Int?, latest = Int64.min
        for i in frames.indices {
            if let start = frames[i].sourceTimeUs, start <= time, start >= latest { index = i; latest = start }
        }
        guard let index, let start = frames[index].sourceTimeUs else { return nil }
        let duration = frames[index].durationUs ?? Int64(frames[index].exposure) * 1_000_000 / Int64(fps)
        return time - start < duration ? index : nil
    }
}
extension RasterDocument {
    func appendMedia(_ asset: MediaAssetRecord) throws {
        var track = record.media ?? MediaTrack(assets: [], clips: [])
        track.assets.append(asset)
        track.clips.append(MediaClipRecord(assetID: asset.id, name: asset.name, durationUs: asset.durationUs))
        let plan = try track.plan()
        track.positionUs = plan.start(index: Int32(track.clips.count - 1))
        track.editID = UUID()
        enableAnimation()
        beginMetadataEdit()
        if record.media == nil, var animation = record.animation {
            var start: Int64 = 0
            for i in animation.frames.indices {
                animation.frames[i].sourceTimeUs = start
                start += Int64(animation.frames[i].exposure) * 1_000_000 / Int64(animation.fps)
            }
            record.animation = animation
        }
        record.media = track
        endMetadataEdit()
    }

    func seekMedia(_ time: Int64) {
        guard record.media != nil else { return }
        record.media?.positionUs = time
        if let animation = record.animation, let index = animation.coverageIndex(at: time), index != animation.selectedIndex {
            selectFrame(index)
        }
    }
    func ensureDrawingCel() throws {
        guard let track = record.media, let animation = record.animation,
              !animation.sharedLayerIDs.contains(activeLayer) else { return }
        if let covered = animation.coverageIndex(at: track.positionUs) {
            if covered != animation.selectedIndex {
                guard coldFrames[animation.frames[covered].id] == nil else {
                    throw DrawingError.message("The drawing at this time is still loading.")
                }
                pendingCelSelection = nil
                installFrame(covered)
            }
            return
        }
        try addFrame(copy: false, sourceTimeUs: track.positionUs)
    }
}

struct ExportSample { let frame: Int?; let startUs: Int64; let durationUs: Int64; let ticks: Int }
struct AnimationRenderPlan {
    let samples: [ExportSample]
    let fps: Double
    let durationUs: Int64
    let reader: MediaFrameReader?
    let snapshot: DocumentSnapshot
    init(_ snapshot: DocumentSnapshot, smooth: Bool) throws {
        self.snapshot = snapshot
        guard let a = snapshot.record.animation else { throw DrawingError.message("Create an animation first.") }
        if let track = snapshot.record.media {
            let reader = try MediaFrameReader(track: track); self.reader = reader
            let rate = smooth ? min(60, track.assets.map(\.frameRate).max() ?? 30) : Double(a.fps)
            let length = reader.plan.durationUs
            let count = Int(ceil(Double(length) * rate / 1e6))
            guard (1...36_000).contains(count) else { throw DrawingError.message("This animation exceeds the export frame limit.") }
            fps = rate; durationUs = length
            let timed = a.frames.indices.filter { a.frames[$0].sourceTimeUs != nil }.sorted { lhs, rhs in
                let left = a.frames[lhs].sourceTimeUs!, right = a.frames[rhs].sourceTimeUs!
                return left == right ? lhs < rhs : left < right
            }
            var upcoming = 0
            samples = (0..<count).map { i in
                let t = Int64(Double(i) / rate * 1e6), end = min(length, Int64(Double(i + 1) / rate * 1e6))
                while upcoming < timed.count && a.frames[timed[upcoming]].sourceTimeUs! <= t { upcoming += 1 }
                var active: Int?
                if upcoming > 0 {
                    let candidate = timed[upcoming - 1], frame = a.frames[candidate]
                    let hold = frame.durationUs ?? Int64(frame.exposure) * 1_000_000 / Int64(a.fps)
                    if t - frame.sourceTimeUs! < hold { active = candidate }
                }
                return ExportSample(frame: active, startUs: t, durationUs: end-t, ticks: 1)
            }
        } else {
            reader = nil; fps = Double(a.fps)
            var tick: Int64 = 0
            samples = a.shared.segments().map { segment in
                let start = tick * 1_000_000 / Int64(a.fps)
                tick += Int64(segment.ticks)
                return ExportSample(frame: Int(segment.index), startUs: start, durationUs: tick * 1_000_000 / Int64(a.fps) - start, ticks: Int(segment.ticks))
            }
            durationUs = tick * 1_000_000 / Int64(a.fps)
        }
    }
    func draw(_ sample: ExportSample, in context: CGContext) throws {
        var drawing = snapshot
        if let i = sample.frame, let frame = snapshot.record.animation?.frames[i] { drawing = try snapshot.atFrame(frame.id) }
        drawing.record.media?.positionUs = sample.startUs
        let rect = CGRect(x: 0, y: 0, width: snapshot.record.width, height: snapshot.record.height)
        try reader?.draw(time: sample.startUs, canvas: rect, in: context)
        try RasterDocument.composite(drawing, in: context, visible: rect, drawingGap: sample.frame == nil)
    }
    func image(_ sample: ExportSample, scale: CGFloat = 1) throws -> CGImage {
        let context = try RasterDocument.context(width: max(1, Int((CGFloat(snapshot.record.width) * scale).rounded())),
                                                 height: max(1, Int((CGFloat(snapshot.record.height) * scale).rounded())))
        context.scaleBy(x: CGFloat(context.width) / CGFloat(snapshot.record.width), y: CGFloat(context.height) / CGFloat(snapshot.record.height))
        let rect = CGRect(x: 0, y: 0, width: snapshot.record.width, height: snapshot.record.height)
        context.setFillColor(snapshot.record.paperColor.cgColor); context.fill(rect)
        try draw(sample, in: context)
        guard let image = context.makeImage() else { throw DrawingError.message("Could not render this animation frame.") }
        return image
    }
}
