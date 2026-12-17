import UniformTypeIdentifiers
import UIKit
import Flutter

#if canImport(tipstroke_media)
import tipstroke_media
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        #if canImport(tipstroke_media)
        VaultResetNotice.shared.install()
        #endif
        // A terminated migration may leave a temporary export behind. Detach
        // only the previous process's cache before a new scene can stage data.
        let files = FileManager.default
        if let cache = files.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let previous = cache.appendingPathComponent("tipstroke-native-copy", isDirectory: true)
            let retired = cache.appendingPathComponent("retired-copy-" + UUID().uuidString)
            if files.fileExists(atPath: previous.path) {
                do {
                    try files.moveItem(at: previous, to: retired)
                    DispatchQueue.global(qos: .utility).async {
                        try? FileManager.default.removeItem(at: retired)
                    }
                } catch {
                    NSLog("Could not retire the previous migration cache: %@", error.localizedDescription)
                }
            }
        }
        return true
    }
}

private final class EditorDisplayRotation: NSObject, FlutterStreamHandler {
    weak var controller: SharedEditorController?
    private var baseTurns = 0
    private var send: FlutterEventSink?
    private var last: Int?

    @objc private func update(_ notification: Notification? = nil) {
        guard let send else { return }
        let turns: Int
        switch UIDevice.current.orientation {
        case .portrait: turns = 0
        case .landscapeLeft: turns = 1
        case .portraitUpsideDown: turns = 2
        case .landscapeRight: turns = 3
        default: return
        }
        let relative = (turns - baseTurns + 4) % 4
        guard relative != last else { return }
        last = relative
        send(relative)
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        send = events
        last = nil
        // Device and interface landscape names refer to opposite edges.
        let orientation = controller?.viewIfLoaded?.window?.windowScene?.interfaceOrientation ?? .unknown
        switch orientation {
        case .landscapeRight: baseTurns = 1
        case .portraitUpsideDown: baseTurns = 2
        case .landscapeLeft: baseTurns = 3
        default: baseTurns = 0
        }
        if orientation != .unknown {
            controller?.drawingOrientation = UIInterfaceOrientationMask(rawValue: 1 << orientation.rawValue)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(update(_:)), name: UIDevice.orientationDidChangeNotification, object: nil
        )
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        update()
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        guard send != nil else { return nil }
        NotificationCenter.default.removeObserver(self, name: UIDevice.orientationDidChangeNotification, object: nil)
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        send = nil
        controller?.drawingOrientation = nil
        return nil
    }
}

private final class SharedEditorController: FlutterViewController, UIPencilInteractionDelegate, UIDragInteractionDelegate, UIDropInteractionDelegate {
    private lazy var files = FlutterMethodChannel(name: "dev.tipstroke/files", binaryMessenger: binaryMessenger)
    private var dragSource: [String:String]?
    private func enableTransfers() {
        view.addInteraction(UIDropInteraction(delegate: self))
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        view.addInteraction(drag)
        files.setMethodCallHandler { [weak self] call, result in
            guard call.method == "arm" else { result(FlutterMethodNotImplemented); return }
            self?.dragSource = call.arguments as? [String:String]
            result(nil)
        }
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] {
        guard let source = dragSource, let token = source["token"],
              let name = source["name"], let type = source["type"] else { return [] }
        dragSource = nil
        let item = NSItemProvider()
        item.suggestedName = name
        let group = DispatchGroup()
        group.enter()
        var file: URL?
        files.invokeMethod("prepare", arguments: token) { result in
            if let path = result as? String { file = URL(fileURLWithPath: path) }
            group.leave()
        }
        item.registerFileRepresentation(forTypeIdentifier: type, fileOptions: [], visibility: .all) { complete in
            group.notify(queue: .main) {
                complete(file, false, file == nil ? CocoaError(.fileReadUnknown) : nil)
            }
            return nil
        }
        let drag = UIDragItem(itemProvider: item)
        let point = session.location(in: view)
        drag.previewProvider = { [weak self] in
            guard let view = self?.view,
                  let snapshot = view.resizableSnapshotView(from: CGRect(x: point.x-44, y: point.y-44, width: 88, height: 88).intersection(view.bounds), afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
            return UIDragPreview(view: snapshot)
        }
        return [drag]
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.localDragSession == nil && session.items.count <= 64 &&
            session.hasItemsConforming(toTypeIdentifiers: ["public.data", "public.image", "public.movie"])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let providers = session.items.map { $0.itemProvider }
        // Providers only guarantee access until the representation callback returns.
        func copyNext(_ paths: [String]) {
            if paths.count == providers.count {
                self.files.invokeMethod("drop", arguments: paths) { _ in
                    DispatchQueue.global().async { try? FileManager.default.removeItem(at: root) }
                }
                return
            }
            let provider = providers[paths.count]
            let types = provider.registeredTypeIdentifiers
            let type = types.first { ["dev.tipstroke.project", "dev.tipstroke.brush", "dev.tipstroke.brush-pack", "com.compuserve.gif"].contains($0) }
                ?? types.first { UTType($0)?.conforms(to: .movie) == true || UTType($0)?.conforms(to: .image) == true }
                ?? types.first { $0 != "public.file-url" } ?? "public.data"
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                do {
                    guard let url else { throw CocoaError(.fileReadUnknown) }
                    let dir = root.appendingPathComponent(String(paths.count))
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let ext = url.pathExtension.isEmpty ? UTType(type)?.preferredFilenameExtension ?? "" : url.pathExtension
                    var name = ((provider.suggestedName ?? url.lastPathComponent) as NSString).lastPathComponent
                    if name.isEmpty || name == "." || name == ".." || name.contains("/") { name = "Imported" }
                    if (name as NSString).pathExtension.isEmpty && !ext.isEmpty { name += "." + ext }
                    let dest = dir.appendingPathComponent(name)
                    try FileManager.default.copyItem(at: url, to: dest)
                    DispatchQueue.main.async { copyNext(paths + [dest.path]) }
                } catch {
                    try? FileManager.default.removeItem(at: root)
                    DispatchQueue.main.async { self.files.invokeMethod("failed", arguments: nil) }
                }
            }
        }
        copyNext([])
    }

    private var drawingFocus: Bool?
    override var prefersStatusBarHidden: Bool {
        drawingFocus != nil || super.prefersStatusBarHidden
    }
    override var prefersHomeIndicatorAutoHidden: Bool {
        drawingFocus == true || super.prefersHomeIndicatorAutoHidden
    }
    var drawingOrientation: UIInterfaceOrientationMask? {
        didSet { setNeedsUpdateOfSupportedInterfaceOrientations() }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        drawingOrientation ?? super.supportedInterfaceOrientations
    }

    private let displayRotation = EditorDisplayRotation()
    private lazy var rotationChannel = FlutterEventChannel(
        name: "dev.tipstroke/display-rotation", binaryMessenger: binaryMessenger
    )
    private let pencil = UIPencilInteraction()
    private lazy var stylusCommands = FlutterMethodChannel(
        name: "dev.tipstroke/stylus", binaryMessenger: binaryMessenger
    )
    private lazy var legacyGallery = FlutterMethodChannel(
        name: "dev.tipstroke/legacy-gallery", binaryMessenger: binaryMessenger
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        enableTransfers()
        displayRotation.controller = self
        rotationChannel.setStreamHandler(displayRotation)
        pencil.isEnabled = false
        pencil.delegate = self
        view.addInteraction(pencil)
        stylusCommands.setMethodCallHandler { [weak self] call, result in
            if call.method == "setDrawingFocus" {
                self?.drawingFocus = call.arguments as? Bool
                self?.setNeedsStatusBarAppearanceUpdate()
                self?.setNeedsUpdateOfHomeIndicatorAutoHidden()
                result(nil)
                return
            }
            if call.method == "legacyDrawingPreferences" {
                let defaults = UserDefaults.standard
                var preferences = [String: Any]()
                for (key, old) in [
                    ("focusedDrawing", "canvas.focused"), ("holdToolPicker", "holdDrawingTools"),
                    ("rotationLocked", "canvas.rotationLocked"), ("hover", "canvas.hoverPreview"),
                    ("holdMs", "finger.holdDelay"), ("smudge", "finger.smudgeStrength"),
                    ("imageSnapping", "photoSnap"), ("imageSnapStrength", "photoSnapStrength")
                ] {
                    if let value = defaults.object(forKey: old) as? NSNumber { preferences[key] = value }
                }
                for (key, binding) in [("drag", FingerBinding.drag), ("hold", .hold), ("two", .two), ("three", .three)] {
                    guard defaults.object(forKey: "finger." + binding.rawValue) != nil else { continue }
                    switch binding.command {
                    case .draw: preferences[key] = "draw"
                    case .navigate: preferences[key] = "navigate"
                    case .smudge: preferences[key] = "smudge"
                    case .pick: preferences[key] = "pick"
                    case .undo: preferences[key] = "undo"
                    case .redo: preferences[key] = "redo"
                    case .disabled: preferences[key] = binding == .drag ? "disabled" : "none"
                    }
                }
                if let angle = defaults.object(forKey: "photoSnapAngle") as? NSNumber {
                    preferences["imageSnapAngle"] = angle.intValue
                }
                if defaults.object(forKey: "fillSeconds") != nil {
                    preferences["fillAnimationMs"] = Int((defaults.fillSeconds * 1000).rounded())
                }
                result(preferences)
                return
            }
            guard call.method == "setEditorActive" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let active = call.arguments as? Bool else {
                result(FlutterError(code: "invalid_argument", message: "Expected an editor activity flag.", details: nil))
                return
            }
            self?.pencil.isEnabled = active
            result(nil)
        }
        legacyGallery.setMethodCallHandler { call, result in
            let store = ProjectStore.shared
            switch call.method {
            case "list":
                store.queue.async {
                    let reply: Any
                    do {
                        let records = try store.publishedIDs().map { id in
                            let record = try? store.metadata(id)
                            return (id: id, name: record?.name ?? id.uuidString,
                                    modified: record?.modified ?? Date.distantPast)
                        }.sorted { $0.modified > $1.modified }
                        var layout = UserDefaults.standard.data(forKey: "gallery.stacks")
                            .flatMap { try? JSONDecoder().decode(GalleryStacks.self, from: $0) } ?? GalleryStacks()
                        layout.reconcile(records.map { $0.id })
                        let items = layout.order.map { id -> [String: Any] in
                            if let stack = layout.stacks[id] {
                                return ["kind": "stack", "id": id.uuidString, "name": stack.name,
                                        "drawingIds": stack.members.map(\.uuidString)]
                            }
                            return ["kind": "drawing", "id": id.uuidString]
                        }
                        reply = ["items": items, "drawings": Dictionary(uniqueKeysWithValues:
                            records.map { ($0.id.uuidString, $0.name) })]
                    } catch {
                        reply = FlutterError(code: "legacy_list", message: error.localizedDescription, details: nil)
                    }
                    DispatchQueue.main.async { result(reply) }
                }
            case "prepareAndroidReplay":
                guard let path = call.arguments as? String else {
                    result(FlutterError(code: "legacy_replay", message: "Missing drawing folder.", details: nil))
                    return
                }
                store.queue.async {
                    let reply: Any
                    do {
                        let project = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
                        let library = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                            appropriateFor: nil, create: false).appendingPathComponent("flutter-ink-lab").resolvingSymlinksInPath()
                        let collection = project.deletingLastPathComponent()
                        guard ["projects", "vault", "trash"].contains(collection.lastPathComponent),
                              collection.deletingLastPathComponent().standardizedFileURL.path == library.standardizedFileURL.path else {
                            throw AndroidProcess.invalid
                        }
                        try AndroidProcess.prepareFlutterReplay(project: project)
                        reply = true
                    } catch {
                        reply = FlutterError(code: "legacy_replay", message: error.localizedDescription, details: nil)
                    }
                    DispatchQueue.main.async { result(reply) }
                }
            case "stage":
                guard let text = call.arguments as? String, let id = UUID(uuidString: text) else {
                    result(FlutterError(code: "legacy_id", message: "Invalid drawing ID.", details: nil))
                    return
                }
                store.queue.async {
                    let reply: Any
                    do {
                        reply = try store.stageFlutterCopy(id)
                    } catch {
                        reply = FlutterError(code: "legacy_copy", message: error.localizedDescription, details: nil)
                    }
                    DispatchQueue.main.async { result(reply) }
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        sendShortcut("pencilTap", for: UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        sendShortcut("pencilTap", for: UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended {
            sendShortcut("pencilSqueeze", for: UIPencilInteraction.preferredSqueezeAction)
        }
    }

    private func sendShortcut(_ gesture: String, for preference: UIPencilPreferredAction) {
        guard pencil.isEnabled, presentedViewController == nil else { return }
        let command: String
        switch preference {
        case .switchEraser: command = "toggleEraser"
        case .switchPrevious: command = "previousTool"
        case .showColorPalette: command = "colors"
        case .showInkAttributes: command = "adjustTip"
        default:
            guard #available(iOS 17.5, *), preference == .showContextualPalette else { return }
            command = "tools"
        }
        stylusCommands.invokeMethod(gesture, arguments: command)
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var projects: FlutterMethodChannel?
    private var pending: [URL] = []

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        for context in contexts {
            let url = context.url
            guard url.isFileURL, ["tipstroke", "zip", "bin"].contains(url.pathExtension.lowercased()) else { continue }
            pending.append(url)
        }
        if !pending.isEmpty { projects?.invokeMethod("available", arguments: nil) }
    }

    private func takeProject(_ result: @escaping FlutterResult) {
        guard !pending.isEmpty else { result(nil); return }
        let source = pending.removeFirst()
        if !pending.isEmpty { projects?.invokeMethod("available", arguments: nil) }
        DispatchQueue.global(qos: .userInitiated).async {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let target = FileManager.default.temporaryDirectory
                .appendingPathComponent("incoming-\(UUID().uuidString).tipstroke")
            do {
                let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 2 * 1024 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
                try FileManager.default.copyItem(at: source, to: target)
                DispatchQueue.main.async { result(target.path) }
            } catch {
                try? FileManager.default.removeItem(at: target)
                DispatchQueue.main.async {
                    result(FlutterError(code: "open_project", message: "Could not read this TipStroke project.", details: nil))
                }
            }
        }
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let engine = FlutterEngine(name: "TipStroke.Drawing", project: nil, allowHeadlessExecution: false)
        precondition(engine.run(), "Could not start Flutter")
        GeneratedPluginRegistrant.register(with: engine)
        projects = FlutterMethodChannel(name: "dev.tipstroke/incoming-projects", binaryMessenger: engine.binaryMessenger)
        projects?.setMethodCallHandler { [weak self] call, result in
            guard call.method == "take", let self else { result(FlutterMethodNotImplemented); return }
            self.takeProject(result)
        }
        self.scene(scene, openURLContexts: connectionOptions.urlContexts)
        window.rootViewController = SharedEditorController(engine: engine, nibName: nil, bundle: nil)
        window.tintColor = .systemOrange
        self.window = window
        window.makeKeyAndVisible()
    }
}
