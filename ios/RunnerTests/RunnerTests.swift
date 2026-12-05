import ActivityKit
import Flutter
import UIKit
import XCTest

@testable import Runner

class RunnerTests: XCTestCase {

  @MainActor
  private func waitForAppWithLiveActivities() async throws {
    guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .phone else {
      throw XCTSkip("Scheduled iPhone Live Activities require iOS 26.")
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      throw XCTSkip("Live Activities are turned off on this device.")
    }
    let flutterReady = XCTNSPredicateExpectation(
      predicate: NSPredicate { _, _ in
        UIApplication.shared.connectedScenes
          .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
          .contains { ($0 as? FlutterViewController)?.isDisplayingFlutterUI == true }
      },
      object: nil
    )
    await fulfillment(of: [flutterReady], timeout: 15)
  }

  @MainActor
  func testScheduledDoseActivityStartsWithUpdatedCountAndEndsImmediately() async throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("Requires iOS 26.") }
    try await waitForAppWithLiveActivities()

    let dueAt = Date().addingTimeInterval(DoseActivityAttributes.leadTime + 8)
    await DoseLiveActivityCoordinator.reconcile([dueAt: 2])
    let activity = try XCTUnwrap(
      Activity<DoseActivityAttributes>.activities.first { $0.attributes.dueAt == dueAt }
    )
    XCTAssertEqual(activity.activityState, .pending)
    XCTAssertEqual(activity.content.state.remainingCount, 2)

    await DoseLiveActivityCoordinator.reconcile([dueAt: 1])
    let started = XCTNSPredicateExpectation(
      predicate: NSPredicate { _, _ in activity.activityState == .active },
      object: nil
    )
    await fulfillment(of: [started], timeout: 25)
    XCTAssertEqual(activity.content.state.remainingCount, 1)

    await DoseLiveActivityCoordinator.reconcile([:])
    XCTAssertFalse(Activity<DoseActivityAttributes>.activities.contains { $0.id == activity.id })
  }

  @MainActor
  func testOverdueDoseAppearsOnFirstRefreshWithoutReappearingAfterDismissal() async throws {
    guard #available(iOS 26.0, *) else { throw XCTSkip("Requires iOS 26.") }
    try await waitForAppWithLiveActivities()

    let latest = Date().addingTimeInterval(-60)
    let earlier = latest.addingTimeInterval(-3600)
    let doses = [earlier: 1, latest: 2]
    await DoseLiveActivityCoordinator.reconcile(doses)
    let activity = try XCTUnwrap(
      Activity<DoseActivityAttributes>.activities.first { $0.attributes.dueAt == latest }
    )
    XCTAssertNotEqual(activity.activityState, .pending)
    XCTAssertEqual(activity.content.state.remainingCount, 2)
    XCTAssertFalse(Activity<DoseActivityAttributes>.activities.contains { $0.attributes.dueAt == earlier })

    await activity.end(nil, dismissalPolicy: .immediate)
    await DoseLiveActivityCoordinator.reconcile(doses)
    XCTAssertFalse(Activity<DoseActivityAttributes>.activities.contains { doses[$0.attributes.dueAt] != nil })

    await DoseLiveActivityCoordinator.reconcile([:])
  }
}
