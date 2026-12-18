import XCTest

final class ProbeUITests: XCTestCase {
  @MainActor
  func testMixedTabs() {
    continueAfterFailure = false
    let app = XCUIApplication(bundleIdentifier: "dev.simplelive.tabsProbe")
    app.launchArguments = ["-ProbeMode", "C", "-ProbeAuto", "NO"]
    app.launch()
    let tabs = app.tabBars.firstMatch
    XCTAssertTrue(tabs.waitForExistence(timeout: 25))
    let detail = app.buttons["Open detail"]
    XCTAssertTrue(detail.waitForExistence(timeout: 20), app.debugDescription)
    func capture(_ name: String) {
      let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
      shot.name = name
      shot.lifetime = .keepAlways
      add(shot)
    }
    for title in ["Follow","Category","Profile","Home","Home"] {
      let button = tabs.buttons[title]
      XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
      button.tap()
      XCTAssertTrue(app.staticTexts["C  /  " + title].waitForExistence(timeout: 6), app.debugDescription)
      XCTAssertTrue(button.isSelected)
      capture(title)
    }
    XCTAssertTrue(app.staticTexts["Changes 4    Repeats 1"].waitForExistence(timeout: 5))
    detail.tap()
    XCTAssertTrue(app.staticTexts["Player placeholder"].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(tabs.waitForNonExistence(timeout: 5))
    capture("detail")
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(tabs.waitForExistence(timeout: 8))
    XCTAssertTrue(detail.waitForExistence(timeout: 8))
    capture("restored")
  }
}
