import UIKit
import TipStrokeShared

final class ResizeCanvasController: UIViewController {
    let snapshot: DocumentSnapshot
    var apply: ((CGRect) -> Void)?
    private let artwork = UIImageView()
    private let border = UIView()
    private let shade = CAShapeLayer()
    private var handles: [UIView] = []
    private let anchors = [(0,0),(1,0),(2,0),(0,1),(2,1),(0,2),(1,2),(2,2)]
    var reduce: ((Int) -> Void)?
    private let originalBounds: CanvasResizeBounds
    private let controls: AppleCanvasResizeBridge
    private var start: CanvasResizeBounds
    private var original: CGRect { rect(originalBounds) }
    private var crop: CGRect { rect(controls.preview) }
    private var toolbar: UIViewController?
    private var scale: CGFloat = 1
    private var origin = CGPoint.zero
    private var dragging = false

    private func rect(_ bounds: CanvasResizeBounds) -> CGRect {
        CGRect(x: CGFloat(bounds.left), y: CGFloat(bounds.top),
               width: CGFloat(bounds.width), height: CGFloat(bounds.height))
    }

    init(snapshot: DocumentSnapshot) {
        self.snapshot = snapshot
        let paper = CanvasResizeBounds(left: 0, top: 0, right: Int32(snapshot.record.width),
                                      bottom: Int32(snapshot.record.height))
        originalBounds = paper
        start = paper
        controls = AppleCanvasResizeBridge(original: paper, residentTiles: Int32(RasterDocument.maximumTiles))
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGray3
        border.backgroundColor = snapshot.record.paperColor
        view.addSubview(border)
        view.addSubview(artwork)
        shade.fillRule = .evenOdd
        shade.fillColor = UIColor.black.withAlphaComponent(0.55).cgColor
        view.layer.addSublayer(shade)
        for (i, anchor) in anchors.enumerated() {
            let handle = UIView()
            handle.tag = i
            let dot = UIView(frame: CGRect(x: 14, y: 14, width: 16, height: 16))
            dot.layer.cornerRadius = 8; dot.backgroundColor = .systemOrange
            handle.addSubview(dot)
            handle.isAccessibilityElement = true
            handle.accessibilityIdentifier = "resize-handle-\(anchor.0)-\(anchor.1)"
            handle.accessibilityLabel = ["Left", "Center", "Right"][anchor.0] + " " + ["top","middle","bottom"][anchor.1]
            handle.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
            handles.append(handle); view.addSubview(handle)
        }
        navigationController?.setNavigationBarHidden(true, animated: false)
        let bar = controls.controller(actions: ResizeActions(self))
        addChild(bar)
        view.addSubview(bar.view)
        bar.didMove(toParent: self)
        toolbar = bar
        let snapshot = self.snapshot
        ProjectStore.shared.queue.async { [weak self] in
            let image = try? ProjectStore.thumbnail(snapshot)
            DispatchQueue.main.async { if let image { self?.artwork.image = UIImage(cgImage: image) } }
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        let barWidth = min(500, max(0, safe.width - 16))
        let barHeight = min(112, safe.height * 0.35)
        toolbar?.view.frame = CGRect(x: safe.midX - barWidth / 2, y: safe.maxY - barHeight,
                                     width: barWidth, height: barHeight)
        if !dragging {
            let previewArea = CGRect(x: safe.minX, y: safe.minY, width: safe.width,
                                     height: max(1, safe.height - barHeight))
            let area = previewArea.insetBy(dx: 24, dy: 24)
            let box = original.union(crop)
            scale = max(0.001, min(area.width / box.width, area.height / box.height) * 0.8)
            origin = CGPoint(x: area.midX - box.midX * scale, y: area.midY - box.midY * scale)
        }
        let pose = CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale)
        artwork.frame = original.applying(pose)
        let frame = crop.applying(pose)
        border.frame = frame
        let path = UIBezierPath(rect: artwork.frame)
        let kept = artwork.frame.intersection(frame)
        if !kept.isNull { path.append(UIBezierPath(rect: kept)) }
        CATransaction.begin(); CATransaction.setDisableActions(true); shade.path = path.cgPath; CATransaction.commit()
        for (i, anchor) in anchors.enumerated() {
            handles[i].bounds.size = CGSize(width: 44, height: 44)
            handles[i].center = CGPoint(x: frame.minX + CGFloat(anchor.0) * frame.width / 2, y: frame.minY + CGFloat(anchor.1) * frame.height / 2)
        }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        guard let handle = gesture.view else { return }
        if gesture.state == .began { dragging = true; start = controls.preview }
        let anchor = anchors[handle.tag], translation = gesture.translation(in: view)
        if gesture.state == .cancelled || gesture.state == .failed {
            controls.preview = start
        } else {
            controls.preview = start.dragged(horizontal: Int32(anchor.0 - 1), vertical: Int32(anchor.1 - 1),
                dx: Int32((translation.x / scale).rounded()), dy: Int32((translation.y / scale).rounded()))
        }
        dragging = gesture.state == .began || gesture.state == .changed
        view.setNeedsLayout()
    }

    private final class ResizeActions: NSObject, AppleCanvasResizeActions {
        weak var editor: ResizeCanvasController?
        init(_ editor: ResizeCanvasController) { self.editor = editor }
        func cancelResize() { editor?.dismiss(animated: true) }
        func resetResize() {
            guard let editor else { return }
            editor.controls.preview = editor.originalBounds
            editor.view.setNeedsLayout()
        }
        func applyResize() {
            guard let editor else { return }
            let action = editor.apply, crop = editor.crop
            editor.dismiss(animated: true) { action?(crop) }
        }
        func reduceResolution(divisor: Int32) {
            guard let editor else { return }
            let action = editor.reduce
            editor.dismiss(animated: true) { action?(Int(divisor)) }
        }
    }
}
