import UIKit

enum FingerCommand: String, CaseIterable {
    case draw = "Draw", navigate = "Navigate canvas", smudge = "Smudge", pick = "Pick color"
    case undo = "Undo", redo = "Redo", disabled = "Disabled"
}
enum FingerBinding: String, CaseIterable {
    case drag = "One-finger drag", hold = "One-finger hold", two = "Two-finger tap", three = "Three-finger tap"
    var choices: [FingerCommand] {
        switch self {
        case .drag: return FingerCommand.allCases
        case .hold: return [.pick, .undo, .redo, .disabled]
        case .two, .three: return [.undo, .redo, .disabled]
        }
    }
    var command: FingerCommand {
        let saved = UserDefaults.standard.string(forKey: "finger." + rawValue).flatMap(FingerCommand.init(rawValue:))
        if let saved, choices.contains(saved) { return saved }
        switch self { case .drag: return .draw; case .hold: return .pick; case .two: return .undo; case .three: return .redo }
    }
    func set(_ value: FingerCommand) { UserDefaults.standard.set(value.rawValue, forKey: "finger." + rawValue) }
}

extension UserDefaults {
    var fillSeconds: Double {
        guard object(forKey: "fillSeconds") != nil else { return 0.5 }
        return min(5, max(0.25, double(forKey: "fillSeconds")))
    }
}
