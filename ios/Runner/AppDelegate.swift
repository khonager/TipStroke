import BackgroundTasks
import UniformTypeIdentifiers
import UIKit
import Flutter

#if canImport(tipstroke_media)
import tipstroke_media
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BrushTestHost.shared.register()
        #if canImport(tipstroke_media)
        VaultResetNotice.shared.install()
        #endif
        return true
    }
}

// Scheduling belongs to the host. The same Flutter worker measures all tips.
private final class BrushTestHost {
    static let shared = BrushTestHost()
    private let identifier = (Bundle.main.bundleIdentifier ?? "dev.tipstroke.app") + ".brush-test.batch"
    private var channel: FlutterMethodChannel?
    private var continuous: BGTask?
    private var registered = false
    private var submitted = false
    private var temporary: UIBackgroundTaskIdentifier = .invalid
    private var total = 0
    private var completed = 0

    func register() {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
                guard let self, self.submitted, let job = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.continuous = job
                job.expirationHandler = { [weak self, weak job] in
                    DispatchQueue.main.async {
                        guard let self, let job, self.continuous === job else { return }
                        self.finish(false)
                        self.channel?.invokeMethod("stop", arguments: nil)
                    }
                }
                job.progress.totalUnitCount = Int64(self.total)
                self.update()
            }
        }
        #endif
    }

    func attach(_ messenger: FlutterBinaryMessenger) {
        let connection = FlutterMethodChannel(name: "dev.tipstroke/brush-test", binaryMessenger: messenger)
        channel = connection
        connection.setMethodCallHandler { [weak self] call, reply in
            guard let self else { reply(FlutterMethodNotImplemented); return }
            switch call.method {
            case "thermal":
                // Use the same stop threshold as Android (3 = severe).
                switch ProcessInfo.processInfo.thermalState {
                case .nominal: reply(0)
                case .fair: reply(2)
                case .serious: reply(3)
                case .critical: reply(4)
                @unknown default: reply(nil)
                }
            case "start":
                self.total = (call.arguments as? Int) ?? 0
                self.completed = 0
                reply(self.start())
            case "progress":
                self.completed = (call.arguments as? Int) ?? 0
                self.update()
                reply(nil)
            case "finish":
                self.finish(call.arguments as? Bool ?? false)
                reply(nil)
            default:
                reply(FlutterMethodNotImplemented)
            }
        }
    }

    private func start() -> Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), registered {
            let request = BGContinuedProcessingTaskRequest(
                identifier: identifier, title: "Testing tips", subtitle: "0 of \(total) sizes")
            // Measurements already run in Flutter. Never enqueue another run.
            request.strategy = .fail
            do {
                try BGTaskScheduler.shared.submit(request)
                submitted = true
                return true
            } catch {
                // Use the ordinary, time-limited background allowance below.
            }
        }
        #endif
        temporary = UIApplication.shared.beginBackgroundTask(withName: "Testing tips") { [weak self] in
            guard let self else { return }
            self.channel?.invokeMethod("suspend", arguments: nil)
            self.endTemporary()
        }
        return temporary != .invalid
    }

    private func update() {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let job = continuous as? BGContinuedProcessingTask {
            job.progress.completedUnitCount = Int64(completed)
            job.updateTitle("Testing tips", subtitle: "\(completed) of \(total) sizes")
        }
        #endif
    }

    private func endTemporary() {
        if temporary != .invalid {
            UIApplication.shared.endBackgroundTask(temporary)
            temporary = .invalid
        }
    }

    private func finish(_ success: Bool) {
        if let job = continuous {
            job.expirationHandler = nil
            job.setTaskCompleted(success: success)
            continuous = nil
        } else if submitted {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
        submitted = false
        endTemporary()
    }

    func detach() {
        finish(false)
        channel?.setMethodCallHandler(nil)
        channel = nil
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

    func sceneDidDisconnect(_ scene: UIScene) {
        BrushTestHost.shared.detach()
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let engine = FlutterEngine(name: "TipStroke.Drawing", project: nil, allowHeadlessExecution: false)
        precondition(engine.run(), "Could not start Flutter")
        GeneratedPluginRegistrant.register(with: engine)
        BrushTestHost.shared.attach(engine.binaryMessenger)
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
