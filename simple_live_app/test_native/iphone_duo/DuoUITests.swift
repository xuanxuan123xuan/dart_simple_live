import XCTest
import UIKit

// Built only in the ephemeral CI checkout. Both processes run on the same
// simulator, so the fixture and screenshots never need a public endpoint.
final class DuoUITests: XCTestCase {
  @MainActor
  func testBookMode() async throws {
    let device = XCUIDevice.shared
    let app = XCUIApplication(bundleIdentifier: "com.simplelive.app")
    func pause(_ seconds: Double) async throws {
      try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
    func pose(_ degrees: Int, _ orientation: UIDeviceOrientation) async throws {
      device.orientation = orientation
      let hinge = try XCTUnwrap(device.hinge, "Selected simulator has no hinge")
      hinge.angle = CGFloat(degrees) * .pi / 180
      try await pause(1.8)
    }
    func capture(_ name: String) async throws {
      try await pause(0.7)
      XCTAssertEqual(app.state, .runningForeground)
      let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
      print("Duo \(name) captured")
    }

    app.launchEnvironment["DUO_UI_TEST"] = "1"
    app.launchEnvironment["DUO_AUTO_ROOM"] = "1"
    app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 45))
    try await pause(8)
    try await capture("startup-home")
    guard ProcessInfo.processInfo.environment["DUO_HINGE_CONTROL"] == "1" else {
      throw XCTSkip(
        "Duo hinge angle automation is disabled because this simulator reports unsupported"
      )
    }
    try await pose(0, .portrait)
    try await capture("01-cover-home")
    try await pose(180, .portrait)
    try await capture("02-open-home")
    try await capture("03-open-room")
    try await pose(90, .portrait)
    try await capture("04-portrait")
    try await pose(90, .landscapeLeft)
    try await capture("09-landscape")
    for (index, angle) in [45, 60, 90, 120, 150].enumerated() {
      try await pose(angle, .portrait)
      try await capture("\(11 + index)-angle-\(angle)")
    }
    try await pose(180, .portrait)
    try await capture("16-open-return")
    try await pose(0, .portrait)
    try await capture("17-cover-return")
  }
}
