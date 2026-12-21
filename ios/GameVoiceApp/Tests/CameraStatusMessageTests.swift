import XCTest
@testable import GameVoiceApp

final class CameraStatusMessageTests: XCTestCase {

    func testStartedProducesNoStatusKey() {
        XCTAssertNil(
            CameraStatusMessage.localizationKey(for: .started, accessDenied: false)
        )
        XCTAssertNil(
            CameraStatusMessage.localizationKey(for: .started, accessDenied: true)
        )
    }

    func testPermissionDeniedKey() {
        XCTAssertEqual(
            CameraStatusMessage.localizationKey(for: .permissionDenied, accessDenied: true),
            "Camera access denied"
        )
        XCTAssertEqual(
            CameraStatusMessage.localizationKey(for: .permissionDenied, accessDenied: false),
            "Camera access denied"
        )
    }

    func testFailedDoesNotLookLikeDenialWhenAccessGranted() {
        XCTAssertEqual(
            CameraStatusMessage.localizationKey(for: .failed, accessDenied: false),
            "Camera failed to start"
        )
    }

    func testFailedFallsBackToDeniedOnlyWhenAccessReallyDenied() {
        XCTAssertEqual(
            CameraStatusMessage.localizationKey(for: .failed, accessDenied: true),
            "Camera access denied"
        )
    }
}
