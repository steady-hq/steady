import 'dart:async';

import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// What the analysis screens read: readings, logged meals and activity,
/// activity samples and settings, for one span of time.
@immutable
final class InsightsData {
  const InsightsData({
    required this.series,
    required this.settings,
    this.meals = const [],
    this.activities = const [],
    this.samples = const [],
  });

  final GlucoseSeries series;
  final AppSettings settings;
  final List<MealEntry> meals;
  final List<ActivityEntry> activities;
  final List<ActivitySample> samples;
}

/// Reads [InsightsData] from the repositories and tells when any of them
/// changed. Shared by the Insights and report Cubits.
final class InsightsInputs {
  InsightsInputs({
    required this.readings,
    required this.logs,
    required this.activity,
    required this.settings,
    required this.clock,
  });

  final GlucoseRepository readings;
  final LogRepository logs;
  final ActivityRepository activity;
  final SettingsStore settings;
  final Clock clock;

  /// Spans longer than this are read at five-minute resolution, which keeps
  /// 90 days to about 26,000 points without changing the figures.
  static const fullResolutionUpTo = Duration(days: 15);

  /// How far back [changes] watches the log.
  static const watchedLog = Duration(days: 400);

  Future<InsightsData> load(TimeRange span) async {
    final resolution = span.duration > fullResolutionUpTo
        ? Resolution.fiveMinutes
        : Resolution.full;
    final (series, entries, samples, s) = await (
      readings.range(span.start, span.end, resolution: resolution),
      logs.range(span.start, span.end),
      activity.range(span.start, span.end),
      settings.read(),
    ).wait;
    return InsightsData(
      series: series,
      settings: s,
      meals: entries.whereType<MealEntry>().toList(),
      activities: entries.whereType<ActivityEntry>().toList(),
      samples: samples,
    );
  }

  /// Fires when readings, logs, activity or settings change.
  Stream<void> changes() {
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<void> out;
    out = StreamController<void>(
      onListen: () {
        void ping(Object? _) => out.add(null);
        final now = clock();
        subs
          ..add(readings.changes.listen(ping))
          ..add(activity.changes.listen(ping))
          ..add(settings.watch().skip(1).listen(ping))
          ..add(
            logs
                .watch(
                  now.subtract(watchedLog),
                  now.add(const Duration(days: 1)),
                )
                .skip(1)
                .listen(ping),
          );
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }
}
