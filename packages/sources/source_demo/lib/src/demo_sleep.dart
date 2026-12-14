import 'package:steady_core/steady_core.dart';

import 'demo_model.dart';

/// Sleep as Apple Health or Health Connect would hand it over for the
/// nights of [model] that ended within the [days] local days up to [now]:
/// one sample per stretch asleep, the brief awakenings left out. A night
/// still going on at [now] is left out, since a health store gets a night
/// once the person wakes.
///
/// Used only by demo mode, so Home and Insights show sleep without a
/// health store.
List<ActivitySample> demoSleepLog(
  DemoModel model,
  DateTime now, {
  int days = 14,
}) {
  const dayMinutes = 1440;
  const minuteMs = 60000;
  final offsetMs = model.utcOffset.inMilliseconds;
  final localMinute = (now.millisecondsSinceEpoch + offsetMs) ~/ minuteMs;
  final today = (localMinute / dayMinutes).floor();
  DateTime at(int day, double minute) => DateTime.fromMillisecondsSinceEpoch(
    ((day * dayMinutes + minute) * minuteMs).round() - offsetMs,
    isUtc: true,
  );
  return [
    for (var day = today - days + 1; day <= today; day++)
      if (model.sleepBefore(day) case final night
          when !at(day, night.last.$2).isAfter(now))
        for (final (start, end) in night)
          ActivitySample(
            start: at(day, start),
            end: at(day, end),
            kind: ActivitySampleKind.sleep,
            value: (end - start).roundToDouble(),
          ),
  ];
}
