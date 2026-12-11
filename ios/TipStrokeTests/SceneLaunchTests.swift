import UIKit
import Flutter
import XCTest
@testable import TipStroke

final class SceneLaunchTests: XCTestCase {
    @MainActor
    func testApplicationSceneOwnsGalleryWindow() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.role == .windowApplication })
        let delegate = try XCTUnwrap(scene.delegate as? SceneDelegate)
        let window = try XCTUnwrap(delegate.window)
        XCTAssertTrue(window.windowScene === scene)
        XCTAssertTrue(window.rootViewController is FlutterViewController)
    }
}
