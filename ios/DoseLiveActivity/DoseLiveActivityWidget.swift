import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DoseLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: DoseActivityAttributes.self) { context in
      let isDue = context.isStale || context.attributes.dueAt <= Date()
      HStack(spacing: 12) {
        Image(systemName: "pills.fill")
          .font(.title2)
          .foregroundStyle(.blue)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(isDue ? "약을 복용할 시간이에요" : "곧 약을 복용할 시간이에요")
            .font(.headline)
          Text("복용할 약 \(context.state.remainingCount)개 · \(context.attributes.dueAt, style: .time)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Text("PillNote에서 복용을 기록해 주세요.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if !isDue {
          countdown(context)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.blue)
        }
      }
      .padding(16)
    } dynamicIsland: { context in
      let isDue = context.isStale || context.attributes.dueAt <= Date()
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: "pills.fill")
            .foregroundStyle(.cyan)
            .accessibilityHidden(true)
        }
        DynamicIslandExpandedRegion(.trailing) {
          if !isDue { countdown(context) }
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 4) {
            Text(isDue ? "약을 복용할 시간이에요" : "곧 약을 복용할 시간이에요")
              .font(.headline)
            Text("복용할 약 \(context.state.remainingCount)개 · \(context.attributes.dueAt, style: .time)")
              .foregroundStyle(.secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } compactLeading: {
        Image(systemName: "pills.fill")
          .foregroundStyle(.cyan)
          .accessibilityLabel("PillNote 복용 알림")
      } compactTrailing: {
        if isDue {
          Text("복용")
        } else {
          countdown(context)
        }
      } minimal: {
        Image(systemName: "pills.fill")
          .foregroundStyle(.cyan)
          .accessibilityLabel("PillNote 복용 알림")
      }
    }
  }

  private func countdown(_ context: ActivityViewContext<DoseActivityAttributes>) -> some View {
    Text(timerInterval: context.attributes.startsAt...context.attributes.dueAt, showsHours: false)
      .monospacedDigit()
      .frame(width: 58)
  }
}
