import Foundation
import Testing
@testable import TipStroke

struct RunnerTests {
  @Test func finderStagesOnlyDisposableCopies() throws {
    let manager = FileManager.default
    let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: folder) }
    let file = folder.appendingPathComponent("Example.tipstroke")
    let bytes = Data([80, 75, 3, 4])
    try bytes.write(to: file)
    let staged = try ProjectInbox.stage(file)
    #expect(staged != file)
    #expect(try Data(contentsOf: staged) == bytes)
    try manager.removeItem(at: staged)
    #expect(try Data(contentsOf: file) == bytes)
    let link = folder.appendingPathComponent("link.tipstroke")
    try manager.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(throws: (any Error).self) { try ProjectInbox.stage(link) }
    try Data().write(to: file)
    #expect(throws: (any Error).self) { try ProjectInbox.stage(file) }
  }
}
