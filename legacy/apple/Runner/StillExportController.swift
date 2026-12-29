import UIKit

struct StillExport {
    enum Format: String, CaseIterable { case png, jpeg = "jpg", webp }
    var format: Format = .png
    var scale: CGFloat = 1
    var quality = 0.9
    var transparent = false
    var name = "TipStroke"
}
