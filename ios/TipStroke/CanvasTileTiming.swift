import CoreGraphics
import Foundation

enum CanvasTileTiming {
    // Swift initializes this once, on the picker's background worker.
    static let nanosPerTile: Int64 = {
        let side = 256
        let space = CGColorSpaceCreateDeviceRGB()
        func tile() -> CGContext? {
            CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                      bytesPerRow: side * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let source = tile(), let target = tile() else { return 0 }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        source.setFillColor(gray: 0.5, alpha: 1)
        source.fill(bounds)
        source.setFillColor(gray: 0.25, alpha: 1)
        target.translateBy(x: 128, y: 128)
        target.rotate(by: 7 * .pi / 180)
        target.translateBy(x: -128, y: -128)
        target.interpolationQuality = .low
        var samples: [Int64] = []
        for index in 0..<9 {
            let start = DispatchTime.now().uptimeNanoseconds
            source.fillEllipse(in: CGRect(x: 40 + index, y: 48, width: 160, height: 160))
            guard let image = source.makeImage() else { return 0 }
            target.draw(image, in: bounds)
            target.flush()
            if index > 0 { samples.append(Int64(DispatchTime.now().uptimeNanoseconds - start)) }
        }
        return samples.sorted()[5]
    }()
}
