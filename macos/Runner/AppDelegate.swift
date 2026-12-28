import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override init() {
    super.init()
    addApplicationLifecycleDelegate(ProjectInbox.shared)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    true
  }
}

/// Finder may launch the app before Dart is listening. The gallery drains this
/// queue after initialization and after returning from an active document.
final class ProjectInbox: NSObject, FlutterAppLifecycleDelegate {
  static let shared = ProjectInbox()
  private var pending = [URL]()
  private var channel: FlutterMethodChannel?
  private let copies = DispatchQueue(label: "dev.tipstroke.mac.import", qos: .userInitiated)

  func connect(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "dev.tipstroke/incoming-projects", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "take" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.take(result)
    }
  }

  @objc(handleOpenURLs:)
  func handleOpenURLs(_ urls: [URL]) -> Bool {
    let drawings = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "tipstroke" }
    guard !drawings.isEmpty else { return false }
    pending.append(contentsOf: drawings)
    channel?.invokeMethod("available", arguments: nil)
    return true
  }

  // Dart disposes the file after import. Never pass it a Finder original.
  static func stage(_ url: URL) throws -> URL {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
    guard url.isFileURL, info.isRegularFile == true, info.isSymbolicLink != true,
          let size = info.fileSize, size > 0, size <= 2 * 1024 * 1024 * 1024 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let temp = FileManager.default.temporaryDirectory
      .appendingPathComponent("incoming-\(UUID().uuidString).tipstroke")
    do {
      try FileManager.default.copyItem(at: url, to: temp)
      let copy = try temp.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
      guard copy.fileSize == size, copy.isRegularFile == true, copy.isSymbolicLink != true else {
        throw CocoaError(.fileReadCorruptFile)
      }
      return temp
    } catch {
      try? FileManager.default.removeItem(at: temp)
      throw error
    }
  }

  private func take(_ result: @escaping FlutterResult) {
    if ProcessInfo.processInfo.environment["TIPSTROKE_MAC_SMOKE"] == "1" {
      // This call originates in the real initialized gallery. Only a visible
      // window qualifies. No file names or user information are emitted.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        if NSApp.windows.contains(where: { $0 is MainFlutterWindow && $0.isVisible }) {
          FileHandle.standardError.write(Data("TIPSTROKE_MAC_GALLERY_READY\n".utf8))
        }
      }
    }
    guard !pending.isEmpty else { result(nil); return }
    let url = pending.removeFirst()
    if !pending.isEmpty { channel?.invokeMethod("available", arguments: nil) }
    copies.async {
      do {
        let temp = try ProjectInbox.stage(url)
        DispatchQueue.main.async {
          if ProcessInfo.processInfo.environment["TIPSTROKE_MAC_SMOKE"] == "1" {
            FileHandle.standardError.write(Data("TIPSTROKE_MAC_STAGED\n".utf8))
          }
          result(temp.path)
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "open_project", message: "Could not read this TipStroke drawing.", details: nil))
        }
      }
    }
  }
}
