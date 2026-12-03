import UIKit
import TipStrokeShared
#if canImport(Flutter) && canImport(FlutterPluginRegistrant)
import Flutter
import FlutterPluginRegistrant
#endif

#if canImport(tipstroke_media)
import tipstroke_media
#endif

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        #if canImport(tipstroke_media)
        VaultResetNotice.shared.install()
        #endif
        return true
    }
}

#if canImport(Flutter) && canImport(FlutterPluginRegistrant)
private final class EditorDisplayRotation: NSObject, FlutterStreamHandler {
    weak var editor: UIViewController?
    private var send: FlutterEventSink?
    private var last: Bool?

    func update() {
        guard let send, let scene = editor?.viewIfLoaded?.window?.windowScene else { return }
        let reversed = scene.interfaceOrientation == .landscapeLeft
        if last != reversed {
            last = reversed
            send(reversed)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        send = events
        last = nil
        update()
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        send = nil
        return nil
    }
}

private final class SharedEditorController: FlutterViewController, UIPencilInteractionDelegate {
    private var drawingFocus: Bool?
    override var prefersStatusBarHidden: Bool {
        drawingFocus != nil || super.prefersStatusBarHidden
    }
    override var prefersHomeIndicatorAutoHidden: Bool {
        drawingFocus == true || super.prefersHomeIndicatorAutoHidden
    }
    let displayRotation = EditorDisplayRotation()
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
        displayRotation.editor = self
        rotationChannel.setStreamHandler(displayRotation)
        pencil.isEnabled = false
        pencil.delegate = self
        view.addInteraction(pencil)
        stylusCommands.setMethodCallHandler { [weak self] call, result in
            if call.method == "setDrawingFocus" {
                self?.drawingFocus = call.arguments as? Bool
                self?.setNeedsStatusBarAppearanceUpdate()
                self?.navigationController?.setNeedsStatusBarAppearanceUpdate()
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
                        let records = try store.list()
                        var layout = UserDefaults.standard.data(forKey: "gallery.stacks")
                            .flatMap { try? JSONDecoder().decode(GalleryStacks.self, from: $0) } ?? GalleryStacks()
                        layout.reconcile(records.map(\.id))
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

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        displayRotation.update()
    }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        sendShortcut(for: UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        sendShortcut(for: UIPencilInteraction.preferredTapAction)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended {
            sendShortcut(for: UIPencilInteraction.preferredSqueezeAction)
        }
    }

    private func sendShortcut(for preference: UIPencilPreferredAction) {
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
        stylusCommands.invokeMethod("shortcut", arguments: command)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.interactivePopGestureRecognizer?.isEnabled = false
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            navigationController?.setNavigationBarHidden(false, animated: animated)
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }
    }
}
#endif

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    #if canImport(Flutter) && canImport(FlutterPluginRegistrant)
    func windowScene(_ windowScene: UIWindowScene, didUpdate previousCoordinateSpace: UICoordinateSpace,
                     interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
                     traitCollection previousTraitCollection: UITraitCollection) {
        let navigation = window?.rootViewController as? UINavigationController
        (navigation?.topViewController as? SharedEditorController)?.displayRotation.update()
    }
    #endif

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let gallery = GalleryController()
        window.rootViewController = GalleryNavigationController(rootViewController: gallery)
        window.tintColor = .systemOrange
        self.window = window
        window.makeKeyAndVisible()
        #if canImport(Flutter) && canImport(FlutterPluginRegistrant)
        gallery.openFlutterEditor(animated: false)
        #endif
    }
}

private final class GalleryNavigationController: UINavigationController {
    override var childForStatusBarHidden: UIViewController? { topViewController }
    override var childForHomeIndicatorAutoHidden: UIViewController? { topViewController }
}

/// Editor sheets reserve a solid header above both UIKit and Compose content.
final class EditorSheetNavigationController: UINavigationController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = .secondarySystemBackground
        appearance.shadowColor = .separator
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.compactScrollEdgeAppearance = appearance
        navigationBar.isTranslucent = false
        navigationBar.tintColor = .label
    }
}

final class CanvasPanelPresentation: UIPresentationController {
    private let backdrop = UIControl()
    override var shouldRemovePresentersView: Bool { false }
    override var frameOfPresentedViewInContainerView: CGRect {
        guard let containerView else { return .zero }
        let safe = containerView.bounds.inset(by: containerView.safeAreaInsets).insetBy(dx: 10, dy: 10)
        let width = min(352, safe.width * 0.94)
        let height = min(540, safe.height * 0.76)
        let x = safe.width > safe.height ? safe.maxX - width : safe.midX - width / 2
        let y = safe.midY - height / 2
        return CGRect(x: x, y: y, width: width, height: height)
    }
    override func presentationTransitionWillBegin() {
        guard let containerView else { return }
        backdrop.frame = containerView.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdrop.addAction(UIAction { [weak self] _ in
            guard let controller = self?.presentedViewController, !controller.isModalInPresentation else { return }
            controller.dismiss(animated: false)
        }, for: .touchUpInside)
        containerView.insertSubview(backdrop, at: 0)
        presentedView?.layer.cornerRadius = 16
        presentedView?.clipsToBounds = true
    }
    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        presentedView?.frame = frameOfPresentedViewInContainerView
    }
}

extension UIViewController {
    func sheetDoneButton() -> UIBarButtonItem {
        let item = UIBarButtonItem(title: "Done", primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        if #available(iOS 26.0, *) { item.hidesSharedBackground = true }
        return item
    }

    func showError(_ error: Error) {
        let previous = UserDefaults.standard.stringArray(forKey: "drawing.errors") ?? []
        let entry = Date().formatted() + " · " + String(error.localizedDescription.prefix(512))
        UserDefaults.standard.set(Array(previous.suffix(39)) + [entry], forKey: "drawing.errors")
        let alert = UIAlertController(title: "TipStroke", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        if presentedViewController == nil { present(alert, animated: true) }
        else { presentedViewController?.present(alert, animated: true) }
    }
}

private enum ImagePickerSetting {
    static let key = "useFilesForImages"
}

extension UserDefaults {
    var useFilesForImages: Bool {
        get { bool(forKey: ImagePickerSetting.key) }
        set { set(newValue, forKey: ImagePickerSetting.key) }
    }
}

final class GalleryController: UICollectionViewController, UICollectionViewDelegateFlowLayout, AppleNewDrawingActions, AppleSettingsActions {
    func closeGallerySettings() { dismiss(animated: true) }

    init() { super.init(collectionViewLayout: UICollectionViewFlowLayout()) }
    required init?(coder: NSCoder) { fatalError("Use init()") }
    private let thumbnails = NSCache<NSUUID, UIImage>()
    private let store = ProjectStore.shared
    var loading = false
    var pickingExports = false
    private var exportingDrawings = false
    var layout = UserDefaults.standard.data(forKey: "gallery.stacks").flatMap { try? JSONDecoder().decode(GalleryStacks.self, from: $0) } ?? GalleryStacks()
    var openStack: UUID?
    var displayed: [UUID] {
        guard !records.isEmpty else { return [] }
        return openStack.flatMap { layout.stacks[$0]?.members } ?? layout.order
    }
    private var records: [UUID: DocumentRecord] = [:]
    private var loadedGallery = false
    func saveLayout() {
        if let data = try? JSONEncoder().encode(layout) { UserDefaults.standard.set(data, forKey: "gallery.stacks") }
        if let openStack, layout.stacks[openStack] == nil { self.openStack = nil }
        updateGalleryActions()
        collectionView.reloadData()
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "TipStroke"
        #if canImport(Flutter) && canImport(FlutterPluginRegistrant)
        let sharedEditor = UIButton(type: .system, primaryAction: UIAction(title: "Flutter editor") { [weak self] _ in
            self?.openFlutterEditor()
        })
        sharedEditor.accessibilityIdentifier = "Open Flutter editor"
        navigationItem.titleView = sharedEditor
        #endif
        overrideUserInterfaceStyle = .dark
        collectionView.backgroundColor = UIColor(red: 0x17/255, green: 0x18/255, blue: 0x1b/255, alpha: 1)
        thumbnails.countLimit = 80
        collectionView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinchCard(_:))))
        collectionView.alwaysBounceVertical = true
        if let flow = collectionViewLayout as? UICollectionViewFlowLayout {
            flow.sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
            flow.minimumInteritemSpacing = 8
            flow.minimumLineSpacing = 12
        }
        collectionView.dragInteractionEnabled = true; collectionView.dragDelegate = self; collectionView.dropDelegate = self
        navigationItem.largeTitleDisplayMode = .never

        updateGalleryActions()

        collectionView.register(GalleryTile.self, forCellWithReuseIdentifier: "drawing")
        collectionView.register(GalleryTile.self, forCellWithReuseIdentifier: "newDrawing")
        collectionView.refreshControl = UIRefreshControl()
        collectionView.refreshControl?.addTarget(self, action: #selector(reload), for: .valueChanged)

    }
    private func updateGalleryActions() {
        title = openStack.flatMap { layout.stacks[$0]?.name } ?? "TipStroke"
        if pickingExports {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.setPicking(false) })
            let share = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: [
                UIAction(title: "Save PNG to Photos") { [weak self] _ in self?.shareSelected(photos: true) },
                UIAction(title: "Share PNG") { [weak self] _ in self?.shareSelected() },
                UIAction(title: "Share TipStroke project") { [weak self] _ in self?.shareSelected(asProject: true) },
                UIAction(title: "Duplicate") { [weak self] _ in self?.changeSelected(delete: false) },
                UIAction(title: "Delete", attributes: .destructive) { [weak self] _ in self?.changeSelected(delete: true) }
            ]))
            share.isEnabled = !(collectionView.indexPathsForSelectedItems ?? []).isEmpty && !exportingDrawings
            share.accessibilityLabel = "Selected drawing actions"
            let all = !displayed.isEmpty && collectionView.indexPathsForSelectedItems?.count == displayed.count
            let toggle = UIBarButtonItem(title: all ? "Deselect all" : "Select all", primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                for row in self.displayed.indices {
                    let path = IndexPath(row: row, section: 0)
                    if all { self.collectionView.deselectItem(at: path, animated: false) }
                    else { self.collectionView.selectItem(at: path, animated: false, scrollPosition: []) }
                }
                self.updateGalleryActions()
            })
            toggle.isEnabled = !exportingDrawings
            navigationItem.rightBarButtonItems = [share, toggle]
        } else {
            let open = UIBarButtonItem(image: UIImage(systemName: "doc.badge.plus"), menu: UIMenu(children: [
                UIAction(title: "From image") { [weak self] _ in self?.chooseGalleryImage() },
                UIAction(title: "Import project, GIF or video") { [weak self] _ in self?.chooseGalleryFile() }
            ]))
            open.accessibilityLabel = "Import"
            let size = UIBarButtonItem(image: UIImage(systemName: "square.grid.2x2"), menu: UIMenu(children:
                [("Compact", 156), ("Medium", 220), ("Large", 320)].map { label, width in
                    UIAction(title: label, state: CGFloat(width) == minimumWidth ? .on : .off) { [weak self] _ in
                        UserDefaults.standard.set(width, forKey: "gallery.width")
                        self?.collectionViewLayout.invalidateLayout()
                        self?.updateGalleryActions()
                    }
                }))
            size.accessibilityLabel = "Preview size"
            let leading = openStack == nil ? open : UIBarButtonItem(title: "Gallery", primaryAction: UIAction { [weak self] _ in
                self?.openStack = nil; self?.saveLayout()
            })
            navigationItem.leftBarButtonItems = [leading, size]
            let select = UIBarButtonItem(image: UIImage(systemName: "checkmark.circle"), primaryAction: UIAction { [weak self] _ in self?.setPicking(true) })
            select.accessibilityLabel = "Select drawings"
            let settings = UIBarButtonItem(image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                let settings = AppleGallerySettings(actions: self).controller()
                settings.modalPresentationStyle = .fullScreen
                self.present(settings, animated: true)
            })
            settings.accessibilityLabel = "Settings"
            navigationItem.rightBarButtonItems = [UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(newDrawing)), select, settings]
        }
    }
    #if canImport(Flutter) && canImport(FlutterPluginRegistrant)
    func openFlutterEditor(route: String = "/", animated: Bool = true) {
        let engine = FlutterEngine(name: "TipStroke.Drawing", project: nil, allowHeadlessExecution: false)
        guard engine.run(withEntrypoint: nil, initialRoute: route) else {
            showError(DrawingError.message("The shared editor could not start."))
            return
        }
        GeneratedPluginRegistrant.register(with: engine)
        let controller = SharedEditorController(engine: engine, nibName: nil, bundle: nil)
        navigationController?.pushViewController(controller, animated: animated)
    }
    #endif

    private func setPicking(_ enabled: Bool) {
        guard !exportingDrawings else { return }
        pickingExports = enabled
        for path in collectionView.indexPathsForSelectedItems ?? [] { collectionView.deselectItem(at: path, animated: false) }
        collectionView.allowsMultipleSelection = enabled
        collectionView.reloadData()
        collectionView.refreshControl?.isEnabled = !enabled
        updateGalleryActions()
    }
    private var selectedDrawingIDs: [UUID] {
        (collectionView.indexPathsForSelectedItems ?? []).sorted().flatMap { path -> [UUID] in
            guard displayed.indices.contains(path.row) else { return [] }
            let id = displayed[path.row]
            return layout.stacks[id]?.members ?? [id]
        }
    }
    private func changeSelected(delete: Bool) {
        let ids = selectedDrawingIDs
        guard !ids.isEmpty, !exportingDrawings else { return }
        func perform() {
            exportingDrawings = true
            updateGalleryActions()
            store.queue.async {
                var failed = 0
                for id in ids {
                    do {
                        if delete { try self.store.delete(id) }
                        else { _ = try self.store.duplicate(id) }
                    } catch { failed += 1 }
                }
                let count = failed
                DispatchQueue.main.async {
                    self.exportingDrawings = false
                    self.setPicking(false)
                    self.reload()
                    if count > 0 { self.showError(DrawingError.message("Could not finish the action for \(count) drawing(s).")) }
                }
            }
        }
        if delete {
            let alert = UIAlertController(title: "Delete \(ids.count) drawing(s)?", message: "This removes the selected drawings from this device.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in perform() })
            present(alert, animated: true)
        } else { perform() }
    }
    private func shareSelected(asProject: Bool = false, photos: Bool = false, drawingIDs: [UUID]? = nil) {
        let ids = drawingIDs ?? selectedDrawingIDs
        guard !ids.isEmpty, !exportingDrawings else { return }
        let selectedLayout = layout
        exportingDrawings = true; updateGalleryActions()
        store.queue.async {
            var urls: [URL] = []
            do {
                if asProject { urls = [try self.store.exportPackage(ids, layout: selectedLayout)] }
                else {
                    for id in ids { try autoreleasepool { urls.append(try self.store.exportPNG(self.store.load(id))) } }
                }
                let files = urls
                DispatchQueue.main.async {
                    self.exportingDrawings = false; self.setPicking(false)
                    self.deliverArtwork(files, photos: photos)
                }
            } catch {
                urls.forEach { try? FileManager.default.removeItem(at: $0) }
                DispatchQueue.main.async { self.exportingDrawings = false; self.updateGalleryActions(); self.showError(error) }
            }
        }
    }
    override func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if pickingExports { updateGalleryActions() }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        reload()
    }
    @objc func reload() {
        store.queue.async {
            let result = Result { try self.store.list() }
            DispatchQueue.main.async {
                self.collectionView.refreshControl?.endRefreshing()
                switch result {
                case .success(let drawings):
                    self.thumbnails.removeAllObjects()
                    self.loadedGallery = true
                    self.records = Dictionary(uniqueKeysWithValues: drawings.map { ($0.id, $0) })
                    self.layout.reconcile(drawings.map(\.id)); self.saveLayout()
                case .failure(let error): self.showError(error)
                }
            }
        }
    }
    @objc private func newDrawing() {
        let screen = view.window?.screen ?? UIScreen.main
        let controller = AppleNewDrawingBridge(actions: self).controller(
            screenWidth: Int32(screen.bounds.width * screen.scale),
            screenHeight: Int32(screen.bounds.height * screen.scale),
            tileBudget: Int32(min(UInt64(RasterDocument.maximumTiles / 3),
                                  ProcessInfo.processInfo.physicalMemory / 128 / (256 * 256 * 4))),
            residentTiles: Int32(RasterDocument.maximumTiles))
        controller.modalPresentationStyle = .overFullScreen
        present(controller, animated: true)
    }
    func cancelNewDrawing() { dismiss(animated: true) }
    func createDrawing(name: String, width: Int32, height: Int32) {
        guard !loading, (16...8192).contains(Int(width)), (16...8192).contains(Int(height)) else { return }
        loading = true
        let document = RasterDocument(name: name, width: Int(width), height: Int(height))
        let snapshot = document.snapshot()
        dismiss(animated: true) {
            self.store.queue.async {
                let result = Result { try self.store.save(snapshot) }
                DispatchQueue.main.async {
                    self.loading = false
                    switch result {
                    case .success: self.navigationController?.pushViewController(EditorController(document: document), animated: true)
                    case .failure(let error): self.showError(error)
                    }
                }
            }
        }
    }
    private var minimumWidth: CGFloat {
        let width = UserDefaults.standard.integer(forKey: "gallery.width")
        return CGFloat([156, 220, 320].contains(width) ? width : 156)
    }
    private weak var galleryPreview: GalleryArtworkPreview?
    @objc private func pinchCard(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .began {
            guard !pickingExports, galleryPreview == nil, let host = navigationController?.view,
                  let path = collectionView.indexPathForItem(at: gesture.location(in: collectionView)),
                  let tile = collectionView.cellForItem(at: path) as? GalleryTile,
                  displayed.indices.contains(path.item), records[displayed[path.item]] != nil, let image = tile.picture.image else { return }
            let id = displayed[path.item]
            let preview = GalleryArtworkPreview(frame: host.bounds, image: image, anchor: tile.picture.convert(tile.picture.bounds, to: host))
            preview.onExpand = { [weak preview] in
                self.store.queue.async {
                    guard let image = try? ProjectStore.thumbnail(self.store.load(id), maxSide: 2048) else { return }
                    DispatchQueue.main.async { preview?.picture.image = UIImage(cgImage: image) }
                }
            }
            host.addSubview(preview)
            galleryPreview = preview
        }
        galleryPreview?.pinch(gesture)
    }
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        let insets = collectionView.adjustedContentInset
        let available = collectionView.bounds.width - insets.left - insets.right - 16
        let columns = max(1, floor((available + 8) / (minimumWidth + 8)))
        let width = max(1, floor((available + 8) / columns) - 8)
        let windowHeight = collectionView.bounds.height - insets.top - insets.bottom
        return CGSize(width: width, height: min(windowHeight < 500 ? windowHeight * 0.32 : 280, minimumWidth * 0.78) + 62)
    }
    override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        loadedGallery ? displayed.count + (openStack == nil && !pickingExports ? 1 : 0) : 0
    }
    override func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        guard displayed.indices.contains(path.item) else {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "newDrawing", for: path) as! GalleryTile
            cell.name.text = "New drawing"
            cell.accessibilityLabel = "New drawing"
            cell.picture.layer.borderWidth = 1
            cell.picture.layer.borderColor = UIColor.systemGray.cgColor
            cell.picture.contentMode = .center
            cell.picture.tintColor = .white
            cell.picture.image = UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 32, weight: .light))
            cell.menuButton.isHidden = true
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "drawing", for: path) as! GalleryTile
        let id = displayed[path.item]
        cell.accessibilityIdentifier = "gallery-\(id.uuidString)"
        let drawing = records[id], stack = layout.stacks[id]
        cell.name.text = drawing?.name ?? stack?.name
        cell.details.text = drawing.map { $0.modified.formatted(date: .numeric, time: .shortened) + "  •  \($0.width) × \($0.height)" } ?? "\(stack?.members.count ?? 0) drawings"
        cell.accessibilityLabel = cell.name.text
        cell.menuButton.isHidden = pickingExports
        cell.menuButton.menu = UIMenu(children: galleryActions(id))
        cell.picture.image = nil
        cell.showStack(stack != nil)
        func load(_ member: UUID, into picture: UIImageView) {
            picture.image = thumbnails.object(forKey: member as NSUUID)
            guard picture.image == nil else { return }
            store.queue.async {
                let image = try? self.store.thumbnail(member)
                DispatchQueue.main.async {
                    guard let image else { return }
                    self.thumbnails.setObject(image, forKey: member as NSUUID)
                    guard cell.accessibilityIdentifier == "gallery-\(id.uuidString)",
                          self.layout.stacks[id]?.members == stack?.members else { return }
                    picture.image = image
                }
            }
        }
        if let stack {
            for (member, slot) in zip(stack.members, cell.stackPreviews) { load(member, into: slot) }
        } else { load(id, into: cell.picture) }
        return cell
    }
    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if pickingExports { updateGalleryActions(); return }
        collectionView.deselectItem(at: indexPath, animated: true)
        guard !loading else { return }
        guard displayed.indices.contains(indexPath.row) else { newDrawing(); return }
        let id = displayed[indexPath.row]
        if layout.stacks[id] != nil { openStack = id; saveLayout(); return }
        loading = true
        store.queue.async {
            let result = Result { try self.store.load(id) }
            DispatchQueue.main.async {
                self.loading = false
                switch result {
                case .success(let snapshot): self.navigationController?.pushViewController(EditorController(document: RasterDocument(snapshot: snapshot)), animated: true)
                case .failure(let error): self.showError(error)
                }
            }
        }
    }
    private func galleryActions(_ id: UUID) -> [UIAction] {
        if let stack = layout.stacks[id] {
            return [UIAction(title: "Rename stack") { _ in self.promptName(stack.name) { self.layout.stacks[id]?.name = $0; self.saveLayout() } },
                    UIAction(title: "Unstack") { _ in self.layout.unstack(id); self.saveLayout() }]
        }
        guard let drawing = records[id] else { return [] }
        var actions = [
            UIAction(title: "Save PNG to Photos") { _ in self.shareSelected(photos: true, drawingIDs: [id]) },
            UIAction(title: "Share PNG") { _ in self.shareSelected(drawingIDs: [id]) },
            UIAction(title: "Rename") { _ in self.promptName(drawing.name) { name in self.changeDrawing { try self.store.rename(id, name: name) } } },
            UIAction(title: "Duplicate") { _ in self.changeDrawing { try self.store.duplicate(id) } },
            UIAction(title: "Delete", attributes: .destructive) { _ in
                let alert = UIAlertController(title: "Delete \(drawing.name)?", message: "This removes the drawing from this device.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in self.changeDrawing { try self.store.delete(id) } })
                self.present(alert, animated: true)
            }]
        #if canImport(Flutter) && canImport(FlutterPluginRegistrant)
        actions.insert(UIAction(title: "Edit a Flutter copy") { [weak self] _ in
            guard let self else { return }
            self.store.queue.async {
                let result = Result { try self.store.stageFlutterCopy(id) }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let staged): self.openFlutterEditor(route: "/native-copy/\(staged)")
                    case .failure(let error): self.showError(error)
                    }
                }
            }
        }, at: 0)
        #endif
        if let parent = openStack { actions.append(UIAction(title: "Move out of stack") { _ in self.layout.moveOut(id, from: parent); self.saveLayout() }) }
        return actions
    }
    private func promptName(_ name: String, save: @escaping (String) -> Void) {
        let alert = UIAlertController(title: "Rename", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = name }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak alert] _ in
            if let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { save(text) }
        })
        present(alert, animated: true)
    }
    private func changeDrawing(_ change: @escaping () throws -> Void) {
        store.queue.async {
            let result = Result { try change() }
            DispatchQueue.main.async {
                self.reload()
                if case .failure(let error) = result { self.showError(error) }
            }
        }
    }
}

final class GalleryTile: UICollectionViewCell {
    let picture = UIImageView(), name = UILabel(), details = UILabel(), menuButton = UIButton(type: .system)
    let stackPreviews = (0..<4).map { _ in UIImageView() }
    func showStack(_ visible: Bool) {
        for preview in stackPreviews { preview.isHidden = !visible; preview.image = nil }
    }
    override var isSelected: Bool { didSet { contentView.layer.borderWidth = isSelected ? 2 : 0 } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 12
        picture.backgroundColor = UIColor(red: 0x29/255, green: 0x2b/255, blue: 0x30/255, alpha: 1)
        for preview in stackPreviews {
            preview.contentMode = .scaleAspectFill
            preview.layer.cornerRadius = 7
            preview.clipsToBounds = true
            preview.backgroundColor = UIColor(white: 0.21, alpha: 1)
            preview.isHidden = true
            picture.addSubview(preview)
        }
        name.font = .preferredFont(forTextStyle: .subheadline)
        details.font = .preferredFont(forTextStyle: .caption2)
        details.textColor = .secondaryLabel
        details.numberOfLines = 2
        menuButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.accessibilityLabel = "Drawing actions"
        contentView.layer.borderColor = tintColor.cgColor
        for item: UIView in [picture, name, details, menuButton] { contentView.addSubview(item) }
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width, height = max(0, contentView.bounds.height - 62)
        picture.frame = CGRect(x: 0, y: 0, width: width, height: height)
        let cellWidth = max(0, (width - 22) / 2), cellHeight = max(0, (height - 22) / 2)
        for (i, preview) in stackPreviews.enumerated() {
            preview.frame = CGRect(x: 8 + CGFloat(i / 2) * (cellWidth + 6), y: 8 + CGFloat(i % 2) * (cellHeight + 6),
                                   width: cellWidth, height: cellHeight)
        }
        name.frame = CGRect(x: 2, y: height + 6, width: width - 44, height: 22)
        details.frame = CGRect(x: 2, y: height + 25, width: width - 44, height: 34)
        menuButton.frame = CGRect(x: width - 44, y: height, width: 44, height: 48)
    }
}
