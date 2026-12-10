import 'package:source_health/source_health.dart';
import 'package:steady/app/content.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import '../../integration_test/flows/e2e_dependencies.dart';

/// A fixed moment used across widget and golden tests.
final testNow = e2eNow;

/// Test dependencies: the demo source, in-memory stores and a fixed clock,
/// starting from [settings].
AppDependencies fakeDependencies({
  AppSettings settings = const AppSettings(),
  DateTime? now,
  List<SourceOption> extraSources = const [],
  ReportSharer? sharer,
  SupportMailer? mailer,
  List<LogEntry> logs = const [],
  ContentRepository? content,
  ReadProgressStore? reads,
  UrlOpener? openUrl,
  WorkoutSource? workouts,
  WorkoutImportStore? workoutImport,
  SleepSource? sleep,
  StepsSource? steps,
  GlucoseExportTarget? exportTarget,
  WorkoutImportStore? glucoseExport,
  Uri? healthAccessUrl,
  LicenseLoader? licenses,
  LiveActivityHost? liveActivity,
  FeatureFlags? flags,
  FeatureFlagStore? flagStore,
  RatingStore? ratingStore,
  ReviewAsker? reviewAsker,
  HealthGlucoseSource? health,
  WorkoutImportStore? sleepImport,
  WorkoutImportStore? stepsImport,
}) => e2eDependencies(
  settings: settings,
  now: now,
  extraSources: extraSources,
  sharer: sharer,
  mailer: mailer,
  logs: logs,
  content: content,
  reads: reads,
  openUrl: openUrl,
  workouts: workouts,
  workoutImport: workoutImport,
  sleep: sleep,
  steps: steps,
  exportTarget: exportTarget,
  glucoseExport: glucoseExport,
  healthAccessUrl: healthAccessUrl,
  licenses: licenses,
  liveActivity: liveActivity,
  flags: flags,
  flagStore: flagStore,
  ratingStore: ratingStore,
  reviewAsker: reviewAsker,
  health: health,
  sleepImport: sleepImport,
  stepsImport: stepsImport,
);

/// Settings of someone past onboarding with sample data connected.
const onboarded = AppSettings(
  activeSource: SourceId.demo,
  disclaimerAccepted: true,
  onboardingComplete: true,
);
