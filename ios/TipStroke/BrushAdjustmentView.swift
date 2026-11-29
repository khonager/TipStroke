import UIKit

private final class AdjustmentSlider: UISlider {
    var followsVerticalTouch = false

    // The vertical control is rotated. Its local x axis runs from the bottom to
    // the top of the screen. Let artists start a drag anywhere on the track.
    private func trackTouch(_ touch: UITouch) {
        let track = trackRect(forBounds: bounds)
        let low = thumbRect(forBounds: bounds, trackRect: track, value: minimumValue).midX
        let high = thumbRect(forBounds: bounds, trackRect: track, value: maximumValue).midX
        guard high != low else { return }
        let fraction = min(1, max(0, (touch.location(in: self).x - low) / (high - low)))
        let next = minimumValue + Float(fraction) * (maximumValue - minimumValue)
        if next != value {
            setValue(next, animated: false)
            sendActions(for: .valueChanged)
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard followsVerticalTouch else { return super.beginTracking(touch, with: event) }
        trackTouch(touch)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard followsVerticalTouch else { return super.continueTracking(touch, with: event) }
        trackTouch(touch)
        return true
    }


    override func trackRect(forBounds bounds: CGRect) -> CGRect {
        let rect = super.trackRect(forBounds: bounds)
        return CGRect(x: rect.minX, y: bounds.midY - 6, width: rect.width, height: 12)
    }
}

/// Full-width tracks with persistent readouts and independent step buttons.
final class BrushAdjustmentView: UIStackView {
    private let slider = AdjustmentSlider()
    private let track = UIView()
    private let header = UIStackView()
    private let steps = UIStackView()
    private lazy var trackHeight = track.heightAnchor.constraint(equalToConstant: 44)
    private lazy var verticalHeaderHeight = header.heightAnchor.constraint(equalToConstant: 52)
    private var verticalTrack = false
    private let minus = UIButton(type: .system)
    private let plus = UIButton(type: .system)
    private let readout = UIButton(type: .system)
    private var currentValue: Float = 1
    var screenUnitsChanged: ((Bool) -> Void)?
    private let title: String
    private let isSize: Bool
    private var range: ClosedRange<Float> = 0...1
    var adjusted: ((Float) -> Void)?
    var finished: (() -> Void)?

    init(title: String, isSize: Bool) {
        self.title = title
        self.isSize = isSize
        super.init(frame: .zero)
        axis = .vertical
        spacing = 2
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .subheadline)
        readout.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        readout.tintColor = UIColor(red: 0.93, green: 0.41, blue: 0.35, alpha: 1)
        readout.showsMenuAsPrimaryAction = true
        for item in [label, UIView(), readout] { header.addArrangedSubview(item) }
        addArrangedSubview(header)
        let accent = readout.tintColor ?? .systemOrange
        slider.minimumTrackTintColor = accent
        slider.maximumTrackTintColor = UIColor(red: 0.28, green: 0.27, blue: 0.33, alpha: 1)
        let thumb = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 38)).image { _ in
            accent.setFill()
            UIBezierPath(roundedRect: CGRect(x: 4, y: 0, width: 4, height: 38), cornerRadius: 2).fill()
        }
        slider.setThumbImage(thumb.withRenderingMode(.alwaysOriginal), for: .normal)
        track.addSubview(slider)
        trackHeight.isActive = true
        addArrangedSubview(track)
        track.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        steps.spacing = 6
        for (button, symbol, direction) in [(minus, "minus", -1), (plus, "plus", 1)] {
            button.setImage(UIImage(systemName: symbol), for: .normal)
            button.accessibilityLabel = (direction < 0 ? "Decrease " : "Increase ") + title.lowercased()
            button.addAction(UIAction { [weak self] _ in self?.step(direction) }, for: .touchUpInside)
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            button.heightAnchor.constraint(equalToConstant: 44).isActive = true
            button.backgroundColor = slider.maximumTrackTintColor
            button.layer.cornerRadius = 12
            steps.addArrangedSubview(button)
        }
        steps.addArrangedSubview(UIView())
        addArrangedSubview(steps)
        slider.accessibilityIdentifier = title
        slider.addTarget(self, action: #selector(changed), for: .valueChanged)
        slider.addTarget(self, action: #selector(ended), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }
    required init(coder: NSCoder) { fatalError("Use init(title:isSize:)") }

    private var trackLength: CGFloat = 205
    func setTrackLength(_ length: CGFloat) {
        trackLength = length
        if verticalTrack { trackHeight.constant = length }
    }

    func useVerticalTrack(_ vertical: Bool) {
        guard vertical != verticalTrack else { return }
        verticalTrack = vertical
        slider.followsVerticalTouch = vertical
        alignment = vertical ? .center : .fill
        verticalHeaderHeight.isActive = vertical
        header.axis = vertical ? .vertical : .horizontal
        header.alignment = vertical ? .center : .fill
        header.arrangedSubviews[1].isHidden = vertical
        trackHeight.constant = vertical ? trackLength : 44
        steps.isHidden = vertical
        if vertical {
            insertArrangedSubview(plus, at: 1)
            insertArrangedSubview(minus, at: 3)
        } else {
            steps.insertArrangedSubview(minus, at: 0)
            steps.insertArrangedSubview(plus, at: 1)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = track.bounds.size
        slider.bounds.size = verticalTrack ? CGSize(width: size.height, height: size.width) : size
        slider.transform = verticalTrack ? CGAffineTransform(rotationAngle: -.pi / 2) : .identity
        slider.center = CGPoint(x: track.bounds.midX, y: track.bounds.midY)
    }

    private func step(_ direction: Int) {
        let delta = Float(direction) * (isSize ? 1 : 0.01)
        adjusted?(min(range.upperBound, max(range.lowerBound, currentValue + delta)))
        finished?()
    }
    func display(_ value: Float, range: ClosedRange<Float>, screenUnits: Bool = false, allowsUnits: Bool = false) {
        self.range = range
        let value = min(range.upperBound, max(range.lowerBound, value))
        slider.value = isSize ? log(value / range.lowerBound) / log(range.upperBound / range.lowerBound)
            : (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        currentValue = value
        let number = isSize ? "\(Int(value.rounded())) \(screenUnits ? "pt" : "px")" : "\(Int((100 * value).rounded()))%"
        readout.setTitle(number + (allowsUnits ? " ▾" : ""), for: .normal)
        readout.accessibilityLabel = title + " options"
        var items: [UIAction] = []
        if allowsUnits {
            for screen in [false, true] {
                items.append(UIAction(title: screen ? "Screen points" : "Canvas pixels", state: screen == screenUnits ? .on : .off) { [weak self] _ in
                    self?.screenUnitsChanged?(screen)
                })
            }
        }
        readout.menu = items.isEmpty ? nil : UIMenu(children: items)
        readout.isUserInteractionEnabled = allowsUnits
        // Keep UISlider’s native accessibility value in track coordinates. Size uses
        // a logarithmic scale, so its brush value cannot describe the thumb position.
        slider.accessibilityLabel = "\(title), \(number)"
        readout.accessibilityIdentifier = title + " readout"
        readout.accessibilityValue = number
    }
    @objc private func changed() {
        let value = isSize ? (range.lowerBound * pow(range.upperBound / range.lowerBound, slider.value)).rounded()
            : ((range.lowerBound + slider.value * (range.upperBound - range.lowerBound)) * 100).rounded() / 100
        adjusted?(value)
        if !slider.isTracking { finished?() }
    }
    @objc private func ended() { finished?() }
}
