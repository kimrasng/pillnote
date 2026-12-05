import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct DoseActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let remainingCount: Int
  }

  static let leadTime: TimeInterval = 15 * 60
  let dueAt: Date

  var startsAt: Date { dueAt.addingTimeInterval(-Self.leadTime) }
}
