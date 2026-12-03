import AVFoundation
import Darwin
import Photos
import LocalAuthentication
import Flutter
import UIKit

public final class TipStrokeMediaPlugin: NSObject, FlutterPlugin, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private let queue = DispatchQueue(label: "dev.tipstroke.media.decode")
    private var fileExport: FlutterResult?
    private var vaultActive = false
    private var vaultCovers: [UIView] = []

    @objc private func coverVault() {
        guard vaultActive, vaultCovers.isEmpty else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for window in scenes.flatMap({ $0.windows }).filter({ $0.isKeyWindow }) {
            let cover = UIView(frame: window.bounds)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cover.backgroundColor = .systemBackground
            window.addSubview(cover)
            vaultCovers.append(cover)
        }
    }

    @objc private func uncoverVault() {
        for cover in vaultCovers { cover.removeFromSuperview() }
        vaultCovers.removeAll()
    }

    private func finishFileExport(_ saved: Bool) {
        let reply = fileExport
        fileExport = nil
        reply?(saved)
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finishFileExport(!urls.isEmpty)
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishFileExport(false)
    }

    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finishFileExport(false)
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "dev.tipstroke/media", binaryMessenger: registrar.messenger())
        let plugin = TipStrokeMediaPlugin()
        VaultResetNotice.shared.install()
        NotificationCenter.default.addObserver(plugin, selector: #selector(coverVault), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(plugin, selector: #selector(uncoverVault), name: UIApplication.didBecomeActiveNotification, object: nil)
        registrar.addMethodCallDelegate(plugin, channel: channel)
    }
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        if call.method.hasPrefix("vaultReset") {
            VaultResetNotice.shared.handle(call, result)
            return
        }
        if call.method == "setVaultActive" {
            vaultActive = call.arguments as? Bool == true
            if !vaultActive { uncoverVault() }
            else if UIApplication.shared.applicationState != .active { coverVault() }
            result(nil)
            return
        }
        if call.method == "authenticateVault" {
            let auth = LAContext()
            var error: NSError?
            guard auth.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
                result(FlutterError(code: "unavailable", message: error?.localizedDescription ?? "Set a device passcode to use the vault.", details: nil))
                return
            }
            auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your TipStroke vault") { [auth] success, error in
                DispatchQueue.main.async {
                    defer { auth.invalidate() }
                    if !success, let failure = error as? LAError,
                       ![LAError.Code.userCancel, .appCancel, .systemCancel].contains(failure.code) {
                        result(FlutterError(code: "authentication", message: failure.localizedDescription, details: nil))
                    } else {
                        result(success)
                    }
                }
            }
            return
        }
        if call.method == "saveFileFromPath" {
            guard fileExport == nil, let args = call.arguments as? [String: String], let path = args["path"],
                  var presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .filter({ $0.activationState == .foregroundActive })
                    .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
                result(FlutterError(code: "export_file", message: "The document picker is unavailable.", details: nil))
                return
            }
            while let next = presenter.presentedViewController { presenter = next }
            let url = URL(fileURLWithPath: path)
            let picker: UIDocumentPickerViewController
            if #available(iOS 14.0, *) {
                picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            } else {
                picker = UIDocumentPickerViewController(url: url, in: .exportToService)
            }
            picker.delegate = self
            fileExport = result
            presenter.present(picker, animated: true)
            picker.presentationController?.delegate = self
            return
        }
        if call.method == "saveToLibrary" || call.method == "saveBatchToLibrary" {
            let args = call.arguments as? [String: Any]
            let files: [[String: String]]
            if call.method == "saveToLibrary", let item = call.arguments as? [String: String] {
                files = [item]
            } else {
                files = args?["files"] as? [[String: String]] ?? []
            }
            let resources = files.compactMap { file -> (URL, String, PHAssetResourceType)? in
                guard let path = file["path"], let name = file["name"], let mime = file["mime"] else { return nil }
                return (URL(fileURLWithPath: path), name, mime == "video/mp4" ? .video : .photo)
            }
            guard !resources.isEmpty, resources.count == files.count else {
                result(FlutterError(code: "invalid_export", message: "Missing export data.", details: nil))
                return
            }
            func save() {
                PHPhotoLibrary.shared().performChanges {
                    for (url, name, type) in resources {
                        let options = PHAssetResourceCreationOptions()
                        options.originalFilename = name
                        PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: options)
                    }
                } completionHandler: { success, error in
                    DispatchQueue.main.async {
                        if success { result(nil) }
                        else { result(FlutterError(code: "save_media", message: error?.localizedDescription ?? "Photos could not save this item.", details: nil)) }
                    }
                }
            }
            if #available(iOS 14, *) {
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    if status == .authorized || status == .limited { save() }
                    else {
                        DispatchQueue.main.async {
                            result(FlutterError(code: "permission", message: "Allow TipStroke to add photos in Settings, or save this export to Files.", details: nil))
                        }
                    }
                }
            } else {
                save()
            }
            return
        }
        if call.method == "diagnosticDevice" {
            var system = utsname()
            uname(&system)
            let hardware = withUnsafeBytes(of: &system.machine) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? hardware
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            result("\(model) · iOS \(UIDevice.current.systemVersion) · \(version) (\(build))")
            return
        }
        if ["readEditorLog", "clearEditorLog", "recordEditorError"].contains(call.method) {
            let defaults = UserDefaults.standard
            let entries = defaults.stringArray(forKey: "drawing.errors") ?? []
            switch call.method {
            case "readEditorLog":
                result(entries.isEmpty ? "No drawing errors recorded." : entries.joined(separator: "\n\n"))
            case "clearEditorLog":
                defaults.removeObject(forKey: "drawing.errors")
                result(nil)
            default:
                if let event = (call.arguments as? [String: Any])?["event"] as? String {
                    let line = "\(ISO8601DateFormatter().string(from: Date())) \(event.prefix(8192))"
                    defaults.set(Array(entries.suffix(39)) + [line], forKey: "drawing.errors")
                }
                result(nil)
            }
            return
        }
        if call.method == "legacyBrushLibrary" {
            let defaults = UserDefaults.standard
            var saved = [String: Any]()
            saved["favorites"] = defaults.stringArray(forKey: "tip.pins")
            saved["dock"] = defaults.string(forKey: "tip.dockSlots")
            saved["legacyPins"] = defaults.stringArray(forKey: "tip.dockPins") ?? defaults.stringArray(forKey: "tip.pins")
            if let groups = defaults.string(forKey: "tip.groups.v2") {
                saved["categories"] = groups
                saved["defaultGroupsAdded"] = true
            } else if let groups = defaults.dictionary(forKey: "tip.groups") {
                saved["categories"] = groups.keys.sorted().map { ["name": $0, "tips": groups[$0] as? [String] ?? []] as [String: Any] }
            }
            saved["path"] = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("TipStroke/brush-library.json").path
            saved["libraryOrder"] = defaults.stringArray(forKey: "tip.libraryOrder")
            if (call.arguments as? [String: Any])?["readTuning"] as? Bool == true {
                let pen = defaults.string(forKey: "brush.id")
                saved["penId"] = pen
                saved["eraserId"] = defaults.string(forKey: "tip.eraser")
                var pens = [String: String](), erasers = [String: String]()
                for (key, value) in defaults.dictionaryRepresentation() {
                    if key.hasPrefix("tip.tuning."), let value = value as? String {
                        pens[String(key.dropFirst("tip.tuning.".count))] = value
                    } else if key.hasPrefix("tip.eraserTuning."), let value = value as? String {
                        erasers[String(key.dropFirst("tip.eraserTuning.".count))] = value
                    }
                }
                if let pen, let data = defaults.string(forKey: "brush.data") { pens[pen] = data }
                saved["penPackages"] = pens
                saved["eraserPackages"] = erasers
                saved["penSize"] = defaults.object(forKey: "brush.size")
                saved["penOpacity"] = defaults.object(forKey: "brush.opacity")
            }
            result(saved)
            return
        }
        if call.method == "legacyArtistColors" {
            let defaults = UserDefaults.standard
            var values = [String: Any]()
            values["palette"] = defaults.string(forKey: "colors.saved")
            values["recentChannels"] = defaults.string(forKey: "colors.recent")
            values["slots"] = defaults.object(forKey: "colors.slots")
            values["recentSource"] = defaults.object(forKey: "colors.sourceRecent")
            result(values)
            return
        }
        if call.method == "legacyGalleryCardWidth" {
            result(UserDefaults.standard.object(forKey: "gallery.width") as? Int)
            return
        }
        if call.method == "legacyCanvasPresets" {
            let defaults = UserDefaults.standard
            var saved = [String: Any]()
            saved["custom"] = defaults.string(forKey: "canvas.saved")
            saved["default"] = defaults.string(forKey: "canvas.default")
            if let pins = defaults.string(forKey: "canvas.favorites") {
                saved["favorites"] = pins.split(separator: "|").map(String.init)
            }
            result(saved)
            return
        }
        if call.method == "canvasLayerBytes" {
            let bytes = min(UInt64(512 / 3 * 256 * 256 * 4), ProcessInfo.processInfo.physicalMemory / 128)
            result(Int64(bytes))
            return
        }
        guard ["duration", "frame", "videoInfo"].contains(call.method), let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else { result(FlutterMethodNotImplemented); return }
        queue.async {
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
                        guard let data = UIImage(cgImage: image).pngData() else { throw NSError(domain: "TipStrokeMedia", code: 2) }
                        value = FlutterStandardTypedData(bytes: data)
                    }
                    DispatchQueue.main.async { result(value) }
                } catch { DispatchQueue.main.async { result(FlutterError(code: "decode", message: error.localizedDescription, details: nil)) } }
            }
        }
    }
}
