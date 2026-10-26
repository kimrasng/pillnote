import XCTest

final class NativeDriverTests: XCTestCase {
  let bundleID = "kr.kimrasng.pillnote.pillnote"

  func testAllowNotificationPrompt() throws {
    let app = XCUIApplication(bundleIdentifier: bundleID)
    app.activate()
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let allow = springboard.alerts.buttons["Allow"]
    XCTAssertTrue(allow.waitForExistence(timeout: 45), "PillNote notification permission prompt must appear")
    allow.tap()
    XCTAssertFalse(allow.waitForExistence(timeout: 2))
  }

  func testBackgroundAlarm() throws {
    let app = XCUIApplication(bundleIdentifier: bundleID)
    app.activate()
    XCUIDevice.shared.press(.home)
    let background = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "state == %d OR state == %d", XCUIApplication.State.runningBackground.rawValue, XCUIApplication.State.runningBackgroundSuspended.rawValue),
      object: app)
    XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 5), .completed)
    Thread.sleep(forTimeInterval: 25)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let screenshot = XCTAttachment(screenshot: springboard.screenshot())
    screenshot.lifetime = .keepAlways
    add(screenshot)
    app.activate()
  }
}
