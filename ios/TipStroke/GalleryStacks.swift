import UIKit

struct GalleryStacks: Codable {
    struct Stack: Codable {
        var name: String
        var members: [UUID]
    }
    var order: [UUID] = []
    var stacks: [UUID: Stack] = [:]

    mutating func reconcile(_ drawings: [UUID]) {
        let available = Set(drawings)
        for key in Array(stacks.keys) {
            stacks[key]?.members.removeAll { !available.contains($0) }
            if stacks[key]?.members.isEmpty == true { stacks[key] = nil }
        }
        let members = Set(stacks.values.flatMap(\.members))
        order.removeAll { (stacks[$0] == nil && !available.contains($0)) || members.contains($0) }
        let existing = Set(order)
        order = drawings.filter { !existing.contains($0) && !members.contains($0) } + order
    }
    mutating func move(_ id: UUID, onto target: UUID, group: Bool, after: Bool, inside parent: UUID?) {
        guard id != target else { return }
        if let parent {
            guard var rows = stacks[parent]?.members, rows.contains(id), rows.contains(target) else { return }
            rows.removeAll { $0 == id }
            guard let index = rows.firstIndex(of: target) else { return }
            rows.insert(id, at: index + (after ? 1 : 0)); stacks[parent]?.members = rows
            return
        }
        guard order.contains(id), order.contains(target) else { return }
        order.removeAll { $0 == id }
        guard let index = order.firstIndex(of: target) else { return }
        if group && stacks[id] == nil {
            if stacks[target] != nil { stacks[target]?.members.append(id) }
            else {
                let stack = UUID()
                stacks[stack] = Stack(name: "Stack", members: [target, id])
                order[index] = stack
            }
        } else { order.insert(id, at: index + (after ? 1 : 0)) }
    }
    mutating func unstack(_ id: UUID) {
        guard let index = order.firstIndex(of: id), let stack = stacks.removeValue(forKey: id) else { return }
        order.replaceSubrange(index...index, with: stack.members)
    }
    mutating func moveOut(_ id: UUID, from parent: UUID) {
        guard stacks[parent]?.members.contains(id) == true else { return }
        stacks[parent]?.members.removeAll { $0 == id }
        let index = order.firstIndex(of: parent) ?? 0
        order.insert(id, at: index)
        if stacks[parent]?.members.isEmpty == true { unstack(parent) }
    }
}
