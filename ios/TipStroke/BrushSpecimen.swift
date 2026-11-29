import UIKit
import TipStrokeShared

/// Render one pressure sweep into a private, single-tile document.
enum BrushSpecimen {
    static func image(_ source: NativeBrush, eraser: Bool) throws -> Data? {
        let brush = eraser ? source.asEraser() : source
        let pixel = PixelTool.companion.fromTipId(id: brush.id)
        let document = RasterDocument(name: "", width: pixel == nil ? 112 : 28, height: pixel == nil ? 48 : 12)
        document.record.backgroundARGB = 0xff303238
        guard document.beginStroke() else { return nil }
        if eraser {
            try document.paintPath(CGPath(rect: document.bounds.insetBy(dx: 2, dy: 3), transform: nil),
                                   color: .lightGray, width: 1, filled: true)
        }
        let graphite = GraphiteRenderer()
        let roundStroke = StrokeCoverage()
        let stamp = brush.preset.stamp
        let spread = CGFloat(1 + (stamp?.tiltSize ?? brush.sweepTilt)) * CGFloat(1 + (stamp?.scatter ?? 0))
        let radiusFactor = max(1, spread, CGFloat(brush.pencilPointSize * (1 + 9 * brush.pencilShadeSize)) * 0.1)
        let size = min(40 / radiusFactor, max(2, 4.5 * log2(CGFloat(brush.size))))
        let inset = max(10, 2 + size * radiusFactor)
        let path = brush.path(size: Float(size), opacity: brush.opacity)
        var stamps: [BrushStamp] = []
        var previous: CGPoint?
        for index in 0...28 {
            let t = CGFloat(index) / 28
            var point = CGPoint(x: inset + (112 - 2 * inset) * t, y: 24 - 9 * sin(2 * .pi * t))
            if let pixel {
                let footprint = pixel == .dither ? 3 : 1
                let travel = document.bounds.width - 4 - CGFloat(footprint)
                point = CGPoint(x: 2 + travel * t, y: pixel == .line ? 3 + 5 * t : 5 - 2.5 * sin(2 * .pi * t))
                try document.paintPixelLine(from: previous ?? point, to: point, size: footprint,
                                            color: .white, dither: pixel == .dither)
                previous = point
                continue
            }
            let speed = 1 - CGFloat(brush.speedTaper) * (0.15 + 0.65 * t)
            if let previous {
                let response = 1 - CGFloat(brush.stabilization) * 0.85
                point = CGPoint(x: previous.x + response * (point.x - previous.x),
                                y: previous.y + response * (point.y - previous.y))
            }
            let pressure = 0.12 + 0.88 * sin(.pi * t)
            let radius = speed * size * CGFloat(brush.sizeResponse(pressure: Float(pressure))) / 2
            let alpha = CGFloat(brush.opacity * brush.opacityResponse(pressure: Float(pressure)))
            if brush.usesSweptTip {
                _ = try roundStroke.paintTip(document: document, brush: brush, from: previous ?? point, to: point,
                    size: size, pressure: pressure, tilt: Float(t), roll: 0, speed: speed, opacity: CGFloat(brush.opacity),
                    color: .white, erasing: eraser)
            } else if brush.usesStamps {
                stamps += path.append(x: Float(point.x), y: Float(point.y), pressure: Float(pressure),
                                      tilt: Float(t), time: Double(t) * 0.5)
            } else if brush.engine == "PENCIL" {
                _ = try graphite.paint(document: document, brush: brush, point: point, size: size,
                    pressure: pressure, tilt: Float(t), angle: 0.3, speed: speed, color: .white, opacity: CGFloat(brush.opacity))
            } else {
                _ = try roundStroke.paint(document: document, from: previous ?? point, to: point, radius: radius,
                                  alpha: alpha, hardness: brush.engine == "AIRBRUSH" ? CGFloat(brush.hardness) : 1, color: .white)
            }
            previous = point
        }
        if !stamps.isEmpty {
            _ = try NativeStampRenderer(brush: brush).paint(stamps, color: .white, document: document, erasing: eraser)
        }
        document.endStroke(cancelled: false)
        let context = try RasterDocument.context(width: 112, height: 48)
        if pixel != nil {
            context.interpolationQuality = .none
            context.scaleBy(x: 4, y: 4)
        }
        context.setFillColor(document.record.paperColor.cgColor)
        context.fill(document.bounds)
        try RasterDocument.composite(document.snapshot(), in: context, visible: document.bounds)
        return context.makeImage().flatMap { UIImage(cgImage: $0).pngData() }
    }
}

/// The studio pad uses the editor's native touch handling on a private two-tile sheet.
final class BrushTestPad: UIView {
    private let canvas: CanvasView
    private var current: NativeBrush?

    override init(frame: CGRect) {
        let sheet = RasterDocument(name: "", width: 512, height: 192)
        sheet.record.backgroundARGB = 0xff303238
        canvas = CanvasView(document: sheet)
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = sheet.record.paperColor
        canvas.brushColor = .white
        canvas.sizeInScreenPoints = false
        canvas.quickShapes = false
        canvas.gestureRecognizers?.filter { !($0 is UIHoverGestureRecognizer) }.forEach { $0.isEnabled = false }
        addSubview(canvas)
        canvas.refresh()
    }
    required init?(coder: NSCoder) { fatalError("Use init()") }

    func setBrush(_ brush: NativeBrush) {
        guard brush !== current else { return }
        current = brush
        canvas.cancelStroke()
        canvas.mode = CanvasMode.allCases.first(where: { $0.pixelTip?.tipId == brush.id }) ?? .paint
        canvas.tool = brush.engine == "PENCIL" ? .pencil : brush.engine == "AIRBRUSH" ? .airbrush : .ink
        canvas.brush = brush
        canvas.brushSize = CGFloat(brush.size)
        canvas.brushOpacity = CGFloat(brush.opacity)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let scale = max(bounds.width / canvas.bounds.width, bounds.height / canvas.bounds.height)
        canvas.transform = CGAffineTransform(scaleX: scale, y: scale)
        canvas.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}
