/// Pure Dart logic for Steady: domain models, the glucose series, and the
/// ports (interfaces) that sources, storage and the app code against.
/// Nothing in this package may import Flutter, so all of it runs under
/// `dart test`.
///
/// Fakes for every port are in `package:steady_core/testing.dart`; the
/// shared behaviour suites are in `package:steady_core/contracts.dart`.
library;

export 'src/chart/plot_series.dart';
export 'src/chart/plot_series_builder.dart';
export 'src/clock.dart';
export 'src/flags/feature_flags.dart';
export 'src/ids.dart';
export 'src/insights/build_insights.dart';
export 'src/insights/insight.dart';
export 'src/insights/insight_thresholds.dart';
export 'src/meals/meal_response.dart';
export 'src/meals/unlogged_rises.dart';
export 'src/metrics/agp.dart';
export 'src/metrics/day_parts.dart';
export 'src/metrics/day_summary.dart';
export 'src/metrics/events.dart';
export 'src/metrics/glucose_stats.dart';
export 'src/metrics/night.dart';
export 'src/metrics/sleep.dart';
export 'src/metrics/steps.dart';
export 'src/metrics/stretches.dart';
export 'src/metrics/thresholds.dart';
export 'src/metrics/today.dart';
export 'src/model/activity_sample.dart';
export 'src/model/glance_snapshot.dart';
export 'src/model/glucose_reading.dart';
export 'src/model/log_entry.dart';
export 'src/model/resolution.dart';
export 'src/model/settings.dart';
export 'src/model/snack.dart';
export 'src/model/source_id.dart';
export 'src/model/sync_state.dart';
export 'src/model/target_range.dart';
export 'src/model/time_range.dart';
export 'src/model/trend.dart';
export 'src/model/workout.dart';
export 'src/ports/activity_source.dart';
export 'src/ports/ble_central.dart';
export 'src/ports/glance_publisher.dart';
export 'src/ports/glucose_export_target.dart';
export 'src/ports/glucose_source.dart';
export 'src/ports/live_activity_host.dart';
export 'src/ports/repositories.dart';
export 'src/ports/setup_flow.dart';
export 'src/ports/sleep_source.dart';
export 'src/ports/steps_source.dart';
export 'src/ports/workout_source.dart';
export 'src/score/daily_score.dart';
export 'src/series/glucose_series.dart';
export 'src/sync/derived_updater.dart';
export 'src/sync/glucose_export.dart';
export 'src/sync/glucose_retention.dart';
export 'src/sync/glucose_sync.dart';
export 'src/sync/history_fill.dart';
export 'src/sync/sleep_import.dart';
export 'src/sync/workout_import.dart';
export 'src/units.dart';
export 'src/util/latest.dart';
