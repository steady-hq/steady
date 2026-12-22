/// Apple Health (HealthKit) and Health Connect source: glucose through
/// [HealthGlucoseSource], steps, workouts and sleep through
/// [HealthActivitySource], finished workouts for the log through
/// [HealthWorkoutSource], time asleep through [HealthSleepSource], hourly
/// steps through [HealthStepsSource]; glucose is saved back by
/// [HealthGlucoseExportTarget]. All go through a [HealthGateway]; the
/// real one is [PluginHealthGateway], tests use `FakeHealthGateway` from
/// `package:source_health/testing.dart`.
library;

import 'src/health_activity_source.dart';
import 'src/health_gateway.dart';
import 'src/health_glucose_source.dart';
import 'src/health_sleep_source.dart';
import 'src/health_steps_source.dart';
import 'src/health_workout_source.dart';
import 'src/plugin_health_gateway.dart';

export 'src/activity_mapping.dart' show mapActivityRecords;
export 'src/glucose_mapping.dart';
export 'src/health_activity_source.dart';
export 'src/health_connect_permissions.dart';
export 'src/health_diagnostics.dart';
export 'src/health_gateway.dart';
export 'src/health_glucose_export.dart';
export 'src/glucose_save.dart';
export 'src/health_glucose_source.dart';
export 'src/health_sleep_source.dart';
export 'src/health_steps_source.dart';
export 'src/health_workout_source.dart';
export 'src/plugin_health_gateway.dart';
