import 'package:pillnote/domain/dose_schedule.dart';
import 'package:pillnote/models/medication.dart';
import 'package:timezone/timezone.dart' as tz;

/// Untaken doses grouped by their actual scheduled instant.
class DoseReminderPlan {
  DoseReminderPlan._();

  /// [limit] caps future reservations. [lookback] also returns recent slots
  /// that may still have a Live Activity on screen.
  static List<DoseReminder> build({
    required DateTime now,
    required tz.Location location,
    required List<Map<String, dynamic>> pills,
    required List<Map<String, dynamic>> groups,
    required Map<String, dynamic> history,
    required int limit,
    int horizonDays = 366,
    Duration lookback = Duration.zero,
  }) {
    final today = tz.TZDateTime.from(now, location);
    final cutoff = tz.TZDateTime.from(now.subtract(lookback), location);
    final end = tz.TZDateTime(
      location,
      today.year,
      today.month,
      today.day + horizonDays,
    );
    final recent = <DoseReminder>[];
    final upcoming = <DoseReminder>[];
    for (
      var day = tz.TZDateTime(location, cutoff.year, cutoff.month, cutoff.day);
      day.isBefore(end);
      day = tz.TZDateTime(location, day.year, day.month, day.day + 1)
    ) {
      final date = Medication.dateKey(day);
      final taken = <String>{
        for (final entry
            in (history[date] as List? ?? const []).whereType<Map>())
          if (entry['cancelled'] != true && entry['pillId'] != null)
            '${entry['pillId']}|${entry['scheduledTime']}',
      };
      final byInstant = <int, DoseReminder>{};
      for (final dose in DoseSchedule.forDate(
        date: day,
        pills: pills,
        groups: groups,
      )) {
        if (taken.contains(dose.key)) continue;
        final parts = dose.time.split(':').map(int.parse).toList();
        // Construct each calendar day in its zone; adding 24h breaks DST.
        final at = tz.TZDateTime(
          location,
          day.year,
          day.month,
          day.day,
          parts[0],
          parts[1],
        );
        if (!at.isAfter(cutoff)) continue;
        final existing = byInstant[at.millisecondsSinceEpoch];
        byInstant[at.millisecondsSinceEpoch] = DoseReminder(
          at: at,
          doseCount: (existing?.doseCount ?? 0) + 1,
          pillIds: {...?existing?.pillIds, '${dose.pill['id']}'},
        );
      }
      final daily = byInstant.values.toList()
        ..sort((a, b) => a.at.compareTo(b.at));
      for (final dose in daily) {
        (dose.at.isAfter(now) ? upcoming : recent).add(dose);
      }
      if (upcoming.length >= limit) break;
    }
    return [...recent, ...upcoming.take(limit)];
  }
}

class DoseReminder {
  const DoseReminder({
    required this.at,
    required this.doseCount,
    this.pillIds = const {},
  });
  static const payloadPrefix = 'pillnote-dose:';
  final tz.TZDateTime at;
  final int doseCount;
  // Used only in memory to report each medication's confirmed reservation.
  // Identifiers are never included in notification content or payloads.
  final Set<String> pillIds;

  // Stable, positive Android int IDs in a namespace reserved for local doses.
  // Calendar minutes are unique throughout the bounded reservation period.
  int get id =>
      0x40000000 +
      (DateTime.utc(
                at.year,
                at.month,
                at.day,
                at.hour,
                at.minute,
              ).millisecondsSinceEpoch ~/
              60000) %
          0x40000000;
  String get time =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  String get title => 'PillNote 복용 시간 알림';
  String get body => '$time 복용할 약이 $doseCount개 있어요. 오늘 일정을 확인해 주세요.';
  // No medication names or account identifiers appear on the lock screen.
  String payload({required bool exact}) =>
      '$payloadPrefix'
      '${at.millisecondsSinceEpoch}:${at.location.name}:$doseCount:$exact';
}
