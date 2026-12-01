import AVFoundation
import Flutter
import UIKit

public final class TipStrokeMediaPlugin: NSObject, FlutterPlugin {
    private let queue = DispatchQueue(label: "dev.tipstroke.media.decode")
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "dev.tipstroke/media", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(TipStrokeMediaPlugin(), channel: channel)
    }
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        if call.method == "canvasLayerBytes" {
            let bytes = min(UInt64(512 / 3 * 256 * 256 * 4), ProcessInfo.processInfo.physicalMemory / 128)
            result(Int64(bytes))
            return
        }
        guard ["duration", "frame"].contains(call.method), let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else { result(FlutterMethodNotImplemented); return }
        queue.async {
            autoreleasepool {
                let asset = AVURLAsset(url: URL(fileURLWithPath: path))
                do {
                    let value: Any
                    if call.method == "duration" {
                        let seconds = CMTimeGetSeconds(asset.duration)
                        guard seconds.isFinite, seconds > 0 else { throw NSError(domain: "TipStrokeMedia", code: 1) }
                        value = Int64((seconds * 1000).rounded())
                    } else {
                        let ms = (args["ms"] as? NSNumber)?.int64Value ?? 0
                        let edge = CGFloat((args["maxEdge"] as? NSNumber)?.intValue ?? 2048)
                        let generator = AVAssetImageGenerator(asset: asset)
                        generator.appliesPreferredTrackTransform = true
                        generator.maximumSize = CGSize(width: edge, height: edge)
                        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
                        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
                        let image = try generator.copyCGImage(at: CMTime(value: ms, timescale: 1000), actualTime: nil)
                        guard let data = UIImage(cgImage: image).pngData() else { throw NSError(domain: "TipStrokeMedia", code: 2) }
                        value = FlutterStandardTypedData(bytes: data)
                    }
                    DispatchQueue.main.async { result(value) }
                } catch { DispatchQueue.main.async { result(FlutterError(code: "decode", message: error.localizedDescription, details: nil)) } }
            }
        }
    }
}
