import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let decode = DispatchQueue(label: "dev.tipstroke.mac.media", qos: .userInitiated)
  private var media: FlutterMethodChannel?

  // Let Flutter finish/cancel pending edits before the only window disappears.
  override func performClose(_ sender: Any?) {
    NSApp.terminate(sender)
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let messenger = flutterViewController.engine.binaryMessenger
    ProjectInbox.shared.connect(messenger)
    let channel = FlutterMethodChannel(name: "dev.tipstroke/media", binaryMessenger: messenger)
    media = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      self.handleMedia(call, result: result)
    }
    super.awakeFromNib()
  }

  private func handleMedia(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "diagnosticDevice" {
      let os = ProcessInfo.processInfo.operatingSystemVersionString
      let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
      result("macOS \(os) · TipStroke \(build)")
      return
    }
    if call.method == "canvasLayerBytes" {
        let bytes = min(UInt64(512 / 3 * 256 * 256 * 4), ProcessInfo.processInfo.physicalMemory / 128)
        result(Int64(bytes))
        return
    }
    guard ["duration", "frame", "videoInfo"].contains(call.method), let args = call.arguments as? [String: Any],
          let path = args["path"] as? String else { result(FlutterMethodNotImplemented); return }
    decode.async {
        autoreleasepool {
            let asset = AVURLAsset(url: URL(fileURLWithPath: path))
            do {
                let value: Any
                if call.method == "duration" || call.method == "videoInfo" {
                    let seconds = CMTimeGetSeconds(asset.duration)
                    guard seconds.isFinite, seconds > 0 else { throw NSError(domain: "TipStrokeMedia", code: 1) }
                    let milliseconds = Int64((seconds * 1000).rounded())
                    if call.method == "videoInfo" {
                        guard let track = asset.tracks(withMediaType: .video).first else {
                            throw NSError(domain: "TipStrokeMedia", code: 3)
                        }
                        let rect = CGRect(origin: .zero, size: track.naturalSize)
                            .applying(track.preferredTransform).standardized
                        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else {
                            throw NSError(domain: "TipStrokeMedia", code: 3)
                        }
                        value = ["durationMs": milliseconds, "width": Int64(rect.width.rounded()),
                                 "height": Int64(rect.height.rounded()), "frameRate": Double(track.nominalFrameRate)]
                    } else {
                        value = milliseconds
                    }
                } else {
                    let ms = (args["ms"] as? NSNumber)?.int64Value ?? 0
                    let edge = CGFloat((args["maxEdge"] as? NSNumber)?.intValue ?? 2048)
                    let generator = AVAssetImageGenerator(asset: asset)
                    generator.appliesPreferredTrackTransform = true
                    generator.maximumSize = CGSize(width: edge, height: edge)
                    generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
                    generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
                    let image = try generator.copyCGImage(at: CMTime(value: ms, timescale: 1000), actualTime: nil)
                    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw NSError(domain: "TipStrokeMedia", code: 2) }
                    value = FlutterStandardTypedData(bytes: data)
                }
                DispatchQueue.main.async { result(value) }
            } catch { DispatchQueue.main.async { result(FlutterError(code: "decode", message: error.localizedDescription, details: nil)) } }
        }
    }
  }
}
