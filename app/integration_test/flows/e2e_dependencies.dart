import 'package:source_demo/source_demo.dart';
import 'package:source_health/source_health.dart';
import 'package:steady/app/content.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_data/steady_data.dart' show ContentUpdater;
import 'package:steady_features/steady_features.dart';

/// A fixed moment every flow runs at.
final e2eNow = DateTime(2026, 11, 30, 9, 41);

/// Dependencies for end-to-end runs: the real app wiring, but with the
/// demo glucose source, in-memory stores and a fixed clock so flows are
/// deterministic and need no network, Health permissions or sensor.
///
/// [settings] is where the run starts: a fresh install by default. Pass a
/// [clock] to move time forward during a flow. With [health] the phone
/// has a health store: its glucose source, and workouts, sleep, steps and
/// saving through the same gateway unless given.
AppDependencies e2eDependencies({
  DateTime? now,
  AppSettings settings = const AppSettings(),
  List<SourceOption> extraSources = const [],
  ReportSharer? sharer,
  SupportMailer? mailer,
  FakeClock? clock,
  List<LogEntry> logs = const [],
  ContentRepository? content,
  ContentUpdater? contentUpdater,
  ReadProgressStore? reads,
  UrlOpener? openUrl,
  WorkoutSource? workouts,
  WorkoutImportStore? workoutImport,
  SleepSource? sleep,
  WorkoutImportStore? sleepImport,
  StepsSource? steps,
  WorkoutImportStore? stepsImport,
  GlucoseExportTarget? exportTarget,
  WorkoutImportStore? glucoseExport,
  Uri? healthAccessUrl,
  LicenseLoader? licenses,
  GlancePublisher? glance,
  LiveActivityHost? liveActivity,
  FeatureFlags? flags,
  FeatureFlagStore? flagStore,
  RatingStore? ratingStore,
  ReviewAsker? reviewAsker,
  HealthGlucoseSource? health,
  Duration? uiTick,
}) {
  final fake = clock ?? FakeClock(now ?? e2eNow);
  final demo = DemoGlucoseSource(
    clock: fake.call,
    // Local meal times, so every flow sees the same day in any time zone.
    utcOffset: fake.now.timeZoneOffset,
    connected: settings.activeSource == SourceId.demo,
    // Flows drive time explicitly; keep the live timer out of the way.
    liveInterval: const Duration(days: 1),
  );
  return AppDependencies(
    clock: fake.call,
    catalog: SourceCatalog([
      SourceOption(
        source: demo,
        name: 'Sample data',
        description: 'A simulated curve to explore the app without a sensor.',
        tag: 'Demo',
      ),
      if (health != null) healthOption(health),
      ...extraSources,
    ]),
    healthGlucose: health,
    askHealthReads: health?.gateway.requestReadAccess,
    settings: InMemorySettingsStore(settings),
    readings: InMemoryGlucoseRepository(),
    logs: InMemoryLogRepository(entries: logs),
    activity: InMemoryActivityRepository(),
    syncState: InMemorySyncStateStore(),
    syncEvery: null,
    content: content,
    contentUpdater: contentUpdater,
    reads: reads,
    openUrl: openUrl,
    // The site's pages open in a sheet in the app; flows record the link.
    openPage: (_, url) async => openUrl?.call(url),
    workouts:
        workouts ??
        (health == null ? null : HealthWorkoutSource(gateway: health.gateway)),
    workoutImport: workoutImport,
    sleepImport: sleepImport,
    stepsImport: stepsImport,
    sleep:
        sleep ??
        (health == null ? null : HealthSleepSource(gateway: health.gateway)),
    steps:
        steps ??
        (health == null ? null : HealthStepsSource(gateway: health.gateway)),
    exportTarget:
        exportTarget ??
        (health == null
            ? null
            : HealthGlucoseExportTarget(gateway: health.gateway)),
    glucoseExport: glucoseExport,
    healthAccessUrl: healthAccessUrl,
    licenses: licenses ?? () async => sampleLicenseNotices,
    reportSharer: sharer ?? RecordingSharer(),
    supportMailer: mailer ?? RecordingMailer(),
    uiTick: uiTick,
    glance: glance ?? const NoopGlancePublisher(),
    liveActivityHost: liveActivity ?? const NoLiveActivityHost(),
    flags: flags,
    flagStore: flagStore,
    ratingStore: ratingStore,
    reviewAsker: reviewAsker,
  );
}

const _mit =
    'Copyright (c) 2018 The Authors\n\nPermission is hereby granted, free of '
    'charge, to any person obtaining a copy of this software, to deal in the '
    'Software without restriction.';
const _bsd3 =
    'Copyright 2014 The Flutter Authors. All rights reserved.\n\n'
    '$_bsd3Terms';
const _bsd3Terms =
    'Redistribution and use in source and binary forms, with or without '
    'modification, are permitted provided that the following conditions are '
    'met: Neither the name of Google Inc. nor the names of its contributors '
    'may be used to endorse or promote products derived from this software.';
const _apache = 'Apache License\nVersion 2.0, January 2004';

/// A small fixed set of license notices, so flows and goldens do not
/// change when a dependency does. The device run also checks the real
/// registry (`integration_test/app_test.dart`).
const sampleLicenseNotices = <LicenseNotice>[
  (packages: ['flutter', 'skia'], text: _bsd3),
  (packages: ['bloc', 'flutter_bloc'], text: _mit),
  (packages: ['go_router'], text: _bsd3),
  (packages: ['abseil-cpp'], text: _apache),
  // A test tool: bundled by the build, not part of the app.
  (packages: ['mocktail'], text: _mit),
  // The same terms under another copyright line: shown once.
  (packages: ['skia'], text: 'Copyright 2011 Google Inc.\n\n$_bsd3Terms'),
  (
    packages: ['sqlite3'],
    text:
        'The author disclaims copyright to this '
        'source code. In place of a legal notice, here is a blessing: May you '
        'do good and not evil. This code is in the public domain.',
  ),
];

/// Stands in for the share sheet: keeps what was shared.
/// Records support emails instead of opening Mail; [outcome] is how the
/// person left the mail sheet.
final class RecordingMailer implements SupportMailer {
  RecordingMailer({this.outcome = MailOutcome.sent});

  MailOutcome outcome;
  final composed = <SupportEmail>[];
  final shared = <SupportEmail>[];

  @override
  Future<MailOutcome> compose(SupportEmail email) async {
    composed.add(email);
    return outcome;
  }

  @override
  Future<void> share(SupportEmail email) async => shared.add(email);
}

final class RecordingSharer implements ReportSharer {
  final shared = <({List<int> bytes, String fileName, String subject})>[];

  @override
  Future<bool> share(
    List<int> bytes, {
    required String fileName,
    required String subject,
  }) async {
    shared.add((bytes: bytes, fileName: fileName, subject: subject));
    return true;
  }
}
