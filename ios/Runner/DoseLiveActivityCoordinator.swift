import ActivityKit
import Flutter
import UIKit
import os

enum DoseLiveActivityChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "kr.kimrasng.pillnote/dose_live_activities",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "reconcile" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .phone else {
        result(nil)
        return
      }
      guard let doses = call.arguments as? [[String: Int]] else {
        result(FlutterError(code: "invalid_doses", message: nil, details: nil))
        return
      }
      var counts: [Date: Int] = [:]
      for dose in doses {
        guard let at = dose["at"], let count = dose["count"], count > 0 else { continue }
        counts[Date(timeIntervalSince1970: Double(at) / 1000)] = count
      }
      Task { @MainActor in
        await DoseLiveActivityCoordinator.reconcile(counts)
        result(nil)
      }
    }
  }
}

@available(iOS 26.0, *)
@MainActor
enum DoseLiveActivityCoordinator {
  private typealias DoseActivity = Activity<DoseActivityAttributes>
  private static let logger = Logger(subsystem: "kr.kimrasng.pillnote", category: "DoseLiveActivity")
  private static let requestedDosesKey = "pillnote.requestedDoseActivities"
  private static let startAlert = AlertConfiguration(
    title: "PillNote 복용 알림",
    body: "15분 뒤에 복용할 약이 있어요.",
    sound: .default
  )

  // Calls are serialized by the Flutter reminder service.
  static func reconcile(_ counts: [Date: Int]) async {
    let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
    let defaults = UserDefaults.standard
    let savedRequests = Set(defaults.array(forKey: requestedDosesKey) as? [Date] ?? [])
    var requested = enabled ? savedRequests.intersection(counts.keys) : []
    defer {
      if requested != savedRequests {
        defaults.set(Array(requested), forKey: requestedDosesKey)
      }
    }
    var reserved: [Date: DoseActivity] = [:]
    for activity in DoseActivity.activities {
      if activity.activityState == .ended || activity.activityState == .dismissed { continue }
      let dueAt = activity.attributes.dueAt
      guard enabled, let count = counts[dueAt], reserved[dueAt] == nil else {
        await activity.end(nil, dismissalPolicy: .immediate)
        continue
      }
      reserved[dueAt] = activity
      requested.insert(dueAt)
      if activity.content.state.remainingCount != count {
        // ActivityKit requires an alert configuration on pending updates, too.
        await activity.update(
          content(dueAt: dueAt, count: count),
          alertConfiguration: activity.activityState == .pending ? startAlert : nil
        )
      }
    }

    guard enabled, UIApplication.shared.applicationState != .background else { return }
    let now = Date()
    let latestOverdue = counts.keys.filter { $0 <= now }.max()
    for (dueAt, count) in counts.sorted(by: { $0.key < $1.key }) {
      guard reserved[dueAt] == nil, dueAt > now || dueAt == latestOverdue else { continue }
      // Recover the most recent overdue dose when it was never scheduled.
      // Once a card could have been shown, respect dismissal across launches.
      let startsAt = dueAt.addingTimeInterval(-DoseActivityAttributes.leadTime)
      guard startsAt > now || !requested.contains(dueAt) else { continue }
      do {
        reserved[dueAt] = try request(dueAt: dueAt, count: count)
        requested.insert(dueAt)
      } catch let error as ActivityAuthorizationError
        where error == .targetMaximumExceeded || error == .globalMaximumExceeded {
        // If a schedule edit inserts an earlier dose, make room using the
        // latest pending reservation. Never evict a dose already on screen.
        guard let latest = reserved.values
          .filter({ $0.activityState == .pending })
          .max(by: { $0.attributes.dueAt < $1.attributes.dueAt }),
          latest.attributes.dueAt > dueAt
        else { break }
        await latest.end(nil, dismissalPolicy: .immediate)
        reserved.removeValue(forKey: latest.attributes.dueAt)
        requested.remove(latest.attributes.dueAt)
        do {
          reserved[dueAt] = try request(dueAt: dueAt, count: count)
          requested.insert(dueAt)
        } catch {
          logger.error("Could not replace a scheduled dose activity: \(String(describing: error))")
          break
        }
      } catch {
        logger.error("Could not request a dose activity: \(String(describing: error))")
        break
      }
    }
  }

  private static func content(
    dueAt: Date,
    count: Int
  ) -> ActivityContent<DoseActivityAttributes.ContentState> {
    ActivityContent(state: .init(remainingCount: count), staleDate: dueAt)
  }

  private static func request(dueAt: Date, count: Int) throws -> DoseActivity {
    let attributes = DoseActivityAttributes(dueAt: dueAt)
    let content = content(dueAt: dueAt, count: count)
    if attributes.startsAt <= Date() {
      return try DoseActivity.request(attributes: attributes, content: content)
    }
    return try DoseActivity.request(
      attributes: attributes,
      content: content,
      style: .standard,
      alertConfiguration: startAlert,
      start: attributes.startsAt
    )
  }
}
