import XCTest
import UIKit

// Built only in the ephemeral CI checkout. Both processes run on the same
// simulator, so the fixture and screenshots never need a public endpoint.
final class DuoUITests: XCTestCase {
  @MainActor
  func testBookMode() async throws {
    let device = XCUIDevice.shared
    let app = XCUIApplication(bundleIdentifier: "com.simplelive.app")
    let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let session = URLSession(configuration: .ephemeral)
    func pause(_ seconds: Double) async throws {
      try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
    @discardableResult
    func post(_ path: String, _ body: Data = Data()) async throws -> [String: Any] {
      var request = URLRequest(url: URL(string: "http://127.0.0.1:19347/" + path)!)
      request.httpMethod = "POST"
      request.httpBody = body
      request.timeoutInterval = 50
      let (data, response) = try await session.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw NSError(domain: "Duo.\(path)", code: (response as? HTTPURLResponse)?.statusCode ?? 0)
      }
      return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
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
      let shot = XCUIScreen.main.screenshot()
      let state = try await post("capture?name=" + name, shot.pngRepresentation)
      print("Duo \(name) angle=\(state["hingeAngle"] ?? "?") layout=\(state["layoutKind"] ?? "?")")
      if name.contains("fullscreen") { XCTAssertEqual(state["fullscreen"] as? Bool, true) }
      if !name.contains("home") { XCTAssertEqual(state["loaded"] as? Bool, true) }
    }

    app.launchEnvironment["DUO_UI_TEST"] = "1"
    app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    app.launch()
    var ready = false
    for _ in 0..<45 {
      // A clean simulator may ask for local network access on debug startup.
      if system.alerts.firstMatch.exists {
        let buttons = system.alerts.firstMatch.buttons
        if buttons.count > 0 { buttons.element(boundBy: 0).tap() }
      }
      if (try? await post("state")) != nil { ready = true; break }
      try await pause(1)
    }
    guard ready else {
      XCTFail("Flutter did not start the Duo debug entrypoint")
      return
    }
    try await capture("startup-home")
    try await pose(0, .portrait)
    try await capture("01-cover-home")
    try await pose(180, .portrait)
    try await capture("02-open-home")
    try await post("room")
    for _ in 0..<30 {
      let state = try await post("state")
      if let width = state["videoWidth"] as? Int, width > 0,
         (state["positionMs"] as? Int ?? 0) > 0 { break }
      try await pause(1)
    }
    try await capture("03-open-room")
    try await pose(90, .portrait)
    try await capture("04-portrait")
    try await post("more")
    try await capture("05-portrait-more")
    try await post("dismiss")
    try await pause(0.5)
    try await post("keyboard")
    try await capture("06-portrait-keyboard")
    try await post("dismiss")
    try await pause(0.6)
    try await post("fullscreen")
    try await capture("07-portrait-fullscreen")
    try await pose(90, .landscapeLeft)
    try await capture("08-landscape-fullscreen")
    try await post("exit")
    try await pose(90, .landscapeLeft)
    try await capture("09-landscape")
    try await post("more")
    try await capture("10-landscape-more")
    try await post("dismiss")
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
