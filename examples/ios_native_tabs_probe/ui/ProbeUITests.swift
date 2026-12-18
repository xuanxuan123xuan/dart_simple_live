import XCTest
import XCUIAutomation

final class ProbeUITests: XCTestCase {
  @MainActor
  func testHandoff() throws {
    #if HAS_HINGE
    let hinge = try XCTUnwrap(XCUIDevice.shared.hinge)
    #endif
    let app = XCUIApplication(bundleIdentifier: "dev.simplelive.tabsProbe")
    #if PROBE_MODE_B
    let defaultMode = "B"
    #else
    let defaultMode = "C"
    #endif
    #if PROBE_SOURCE_FILE
    let defaultSource = "file"
    #else
    let defaultSource = "stable-http"
    #endif
    let mode = ProcessInfo.processInfo.environment["PROBE_MODE"] ?? defaultMode
    let layout = ProcessInfo.processInfo.environment["PROBE_LAYOUT"] ?? "dynamic"
    let source = ProcessInfo.processInfo.environment["PROBE_SOURCE"] ?? defaultSource
    let fixed = layout == "fixed" ? "YES" : "NO"
    app.launchArguments = ["-ProbeMode", mode, "-ProbeAuto", "NO", "-ProbeVideo", "YES", "-ProbeFixedVideo", fixed, "-ProbeSource", source]
    print("PROBE mode=\(mode) layout=\(layout) source=\(source)")
    app.launch()
    let started = app.staticTexts["Video playing"].waitForExistence(timeout: 35)
    XCTAssertTrue(started, app.debugDescription)
    let closed = app.windows.firstMatch.frame.size
    sleep(13)
    for i in 1...6 {
      let open = i % 2 == 1
      print("HINGE start \(i) \(Date().timeIntervalSince1970)")
      #if HAS_HINGE
      hinge.angle = open ? .pi : 0
      #else
      XCUIDevice.shared.orientation = open ? .landscapeLeft : .portrait
      #endif
      var size = app.windows.firstMatch.frame.size
      let target = open
      let deadline = Date().addingTimeInterval(5)
      while Date() < deadline {
        let expanded = min(size.width, size.height) > min(closed.width, closed.height)
        if expanded == target { break }
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        size = app.windows.firstMatch.frame.size
      }
      sleep(2)
      size = app.windows.firstMatch.frame.size
      print("HINGE end \(i) \(Date().timeIntervalSince1970) frame=\(size)")
      #if HAS_HINGE
      XCTAssertEqual(min(size.width, size.height) > min(closed.width, closed.height), open)
      #endif
      XCTAssertEqual(app.state, .runningForeground)
    }
    sleep(13)
  }

  @MainActor
  func testMixedTabs() {
    continueAfterFailure = false
    let app = XCUIApplication(bundleIdentifier: "dev.simplelive.tabsProbe")
    app.launchArguments = ["-ProbeMode", "C", "-ProbeAuto", "NO"]
    app.launch()
    // Duo exposes its vertical tab buttons inside a Toolbar.
    let home = app.buttons["Home"]
    XCTAssertTrue(home.waitForExistence(timeout: 25), app.debugDescription)
    let detail = app.buttons["Open detail"]
    XCTAssertTrue(detail.waitForExistence(timeout: 20), app.debugDescription)
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    for title in ["Follow","Category","Profile","Home","Home"] {
      let button = app.buttons[title]
      XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
      button.tap()
      XCTAssertTrue(app.staticTexts["C  /  " + title].waitForExistence(timeout: 6), app.debugDescription)
      XCTAssertTrue(button.isSelected)
      capture(title)
    }
    XCTAssertTrue(app.staticTexts["Changes 4    Repeats 1"].waitForExistence(timeout: 5))
    detail.tap()
    XCTAssertTrue(app.staticTexts["Player placeholder"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(home.waitForNonExistence(timeout: 5), app.debugDescription)
    capture("detail")
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(home.waitForExistence(timeout: 8))
    XCTAssertTrue(detail.waitForExistence(timeout: 8))
    capture("restored")
  }
}
