import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:source_demo/source_demo.dart';
import 'package:source_health/source_health.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_data/steady_data.dart';
import 'package:steady_features/steady_features.dart';

import 'report_sharer.dart';
import 'review_asker.dart';
import 'site_sheet.dart';
import 'support_mailer.dart';
import 'app_version.dart';
import 'content.dart';
import 'file_key_value_store.dart';
import 'background_channel.dart';
import 'background_log.dart';
import 'glance_channel.dart';
import 'health_channel.dart';
import 'live_activity_channel.dart';
import 'libre3_source.dart';
import 'licenses.dart';
import 'secure_secret_store.dart';
import 'startup.dart';

/// Composition root. Everything the UI needs from the outside world is
/// created here, so tests can build the same app with fakes instead.
///
/// Three ways to build it:
/// * [AppDependencies.production]: the real app.
/// * [AppDependencies.demo]: sample data, already connected
///   (`--dart-define=STEADY_MODE=demo`).
/// * the constructor with fakes, from tests and e2e flows.
///
/// Source pieces register in [_productionSources]; storage replaces the
/// in-memory stores in [AppDependencies.production].
class AppDependencies {
  AppDependencies({
    required this.clock,
    required this.catalog,
    required this.settings,
    required this.readings,
    required this.logs,
    required this.activity,
    required this.syncState,
    this.healthGlucose,
    ContentRepository? content,
    this.contentUpdater,
    ReadProgressStore? reads,
    this.workouts,
    WorkoutImportStore? workoutImport,
    this.sleep,
    WorkoutImportStore? sleepImport,
    this.steps,
    WorkoutImportStore? stepsImport,
    this.exportTarget,
    WorkoutImportStore? glucoseExport,
    this.healthAccessUrl,
    this.openHealthAccess,
    this.askHealthReads,
    UrlOpener? openUrl,
    PageOpener? openPage,
    DiagnosticsLog? log,
    this.version = '0.1.0',
    this.syncEvery = const Duration(minutes: 5),
    this.uiTick = const Duration(minutes: 1),
    this.onDispose,
    this.reportSharer = const SystemReportSharer(),
    this.supportMailer = const SystemSupportMailer(),
    this.system = 'iOS 18.1',
    this.model = 'iPhone16,2',
    this.locale = 'en_US',
    this.timeZone = 'UTC',
    this.startRoutes = const [],
    LicenseLoader? licenses,
    ShippedSoftware? shipped,
    this.glance = const NoopGlancePublisher(),
    this.liveActivityHost = const NoLiveActivityHost(),
    FeatureFlags? flags,
    FeatureFlagStore? flagStore,
    RatingStore? ratingStore,
    ReviewAsker? reviewAsker,
    GlobalKey<NavigatorState>? navigatorKey,
  }) : navigatorKey = navigatorKey ?? GlobalKey<NavigatorState>(),
       flags = flags ?? FeatureFlags.store(),
       ratingStore = ratingStore ?? InMemoryRatingStore(),
       reviewAsker = reviewAsker ?? FakeReviewAsker(),
       flagStore = flagStore ?? KeyValueFeatureFlagStore(InMemorySecretStore()),
       _loadLicenses = licenses ?? registryLicenses,
       shipped = shipped ?? shippedSoftware(),
       content = content ?? bundledContent(),
       reads = reads ?? InMemoryReadProgressStore(),
       workoutImport = workoutImport ?? InMemoryWorkoutImportStore(),
       sleepImport = sleepImport ?? InMemoryWorkoutImportStore(),
       stepsImport = stepsImport ?? InMemoryWorkoutImportStore(),
       glucoseExport = glucoseExport ?? InMemoryWorkoutImportStore(),
       openUrl = openUrl ?? openInBrowser,
       openPage = openPage ?? sitePageOpener(openUrl ?? openInBrowser),
       log = log ?? DiagnosticsLog(clock: clock);

  static Future<AppDependencies> fromEnvironment({DiagnosticsLog? log}) async =>
      const String.fromEnvironment('STEADY_MODE') == 'demo'
      ? AppDependencies.demo(
          clock: demoClock(_launchEnv('STEADY_NOW') ?? _nonEmpty(_definedNow)),
          startRoutes:
              (_launchEnv('STEADY_SCREEN') ?? _nonEmpty(_definedScreen))?.split(
                ',',
              ) ??
              const [],
        )
      : AppDependencies.production(log: log);

  /// The same values given at build time with `--dart-define`, for
  /// simulators where the launch environment does not reach the app.
  static const _definedNow = String.fromEnvironment('STEADY_NOW');
  static const _definedScreen = String.fromEnvironment('STEADY_SCREEN');

  static String? _nonEmpty(String value) => value.isEmpty ? null : value;

  /// A launch environment variable, e.g. set with
  /// `SIMCTL_CHILD_STEADY_SCREEN=... xcrun simctl launch` by
  /// `scripts/app_store_screenshots.sh`. Only demo mode reads these.
  static String? _launchEnv(String name) {
    if (kIsWeb) return null;
    final value = Platform.environment[name];
    return value == null || value.isEmpty ? null : value;
  }

  /// The real app: SQLite storage in the app support directory, excluded
  /// from backups. If the database cannot be opened this throws
  /// [StorageUnavailable] and nothing is written: an empty stand-in would
  /// look like a new install (onboarding, no history) while the person's
  /// data is still on the phone. `main` waits and tries again
  /// ([openWhenReadable]).
  ///
  /// The `widgets` lines of the log are also kept in a file
  /// ([BackgroundLogFile]); with [restoreBackgroundLog] (the app, not a
  /// background wake-up) the lines kept by earlier runs come back into the
  /// log.
  static Future<AppDependencies> production({
    Clock clock = systemClock,
    bool restoreBackgroundLog = true,
    DiagnosticsLog? log,
  }) async {
    log ??= DiagnosticsLog(clock: clock);
    SteadyStorage storage;
    Directory? support;
    try {
      support = await getApplicationSupportDirectory();
      storage = await SteadyStorage.open(
        Directory('${support.path}/db'),
        excludeFromBackup: (dir) => _excludeFromBackup(dir, log!),
      );
      log.add('storage', 'opened ${support.path}/db');
    } on Object catch (e) {
      log.add('storage', 'could not open the database: $e');
      // The web has no app directory and no saved data to protect.
      if (!kIsWeb) throw StorageUnavailable(e);
      storage = await SteadyStorage.inMemory();
    }
    if (support != null) {
      final kept = BackgroundLogFile(
        File('${support.path}/background_log.txt'),
      );
      if (restoreBackgroundLog) await kept.restoreInto(log);
      kept.follow(log);
    }
    final content = support == null
        ? null
        : updatableContent(
            File('${support.path}/content_cache.json'),
            log: (m) => log!.add('reads', m),
          );
    final health = await _healthSource(clock, support, log);
    final workouts = health == null
        ? null
        : HealthWorkoutSource(gateway: health.gateway);
    final sleep = health == null
        ? null
        : HealthSleepSource(gateway: health.gateway);
    final steps = health == null
        ? null
        : HealthStepsSource(gateway: health.gateway);
    // Feature flags: this build's defaults, plus the switches saved on
    // the phone in a test build (Settings > Feature flags).
    final flagStore = KeyValueFeatureFlagStore(
      support == null
          ? InMemorySecretStore()
          : FileKeyValueStore(File('${support.path}/feature_flags.json')),
    );
    final flags = FeatureFlags(
      profile: buildProfile,
      overrides: buildProfile == BuildProfile.test
          ? await flagStore.read()
          : const {},
    );
    log.add('flags', describeFlags(flags));
    // LibreLinkUp is offered when its flag is on; a phone already
    // connected to it keeps it either way.
    final active = await storage.settings.read().then(
      (s) => s.activeSource,
      onError: (_) => null,
    );
    final libreLinkUp = offerLibreLinkUp(flags, active)
        ? await _libreLinkUpSource(clock, log)
        : null;
    final libre3 = offerLibre3(flags, active)
        ? _libre3Source(clock, libreLinkUp, log)
        : null;
    final navigator = GlobalKey<NavigatorState>();
    final device = await installedDevice(
      fallbackSystem: kIsWeb
          ? ''
          : '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    );
    return AppDependencies(
      clock: clock,
      catalog: SourceCatalog(
        _productionSources(clock, health, libreLinkUp, libre3),
      ),
      settings: storage.settings,
      readings: storage.glucose,
      logs: storage.logs,
      activity: storage.activity,
      syncState: storage.syncState,
      healthGlucose: health,
      content: content,
      contentUpdater: content == null
          ? null
          : ContentUpdater(repository: content, clock: clock),
      reads: storage.reads,
      workouts: workouts,
      workoutImport: storage.workoutImport,
      sleep: sleep,
      sleepImport: storage.sleepImport,
      steps: steps,
      stepsImport: storage.stepsImport,
      exportTarget: health == null
          ? null
          : HealthGlucoseExportTarget(gateway: health.gateway),
      glucoseExport: storage.glucoseExport,
      // Health access is changed in the Settings app on iOS, which opens
      // at Steady's own page, and in Health Connect on Android.
      healthAccessUrl: !kIsWeb && Platform.isIOS
          ? Uri.parse('app-settings:')
          : null,
      openHealthAccess: !kIsWeb && Platform.isAndroid
          ? openHealthConnectAccess
          : null,
      askHealthReads: health?.gateway.requestReadAccess,
      log: log,
      // The installed app's own version and build, e.g. "26.12.1
      // (2612022045)": the release pipeline sets them (app_version.dart).
      version: await installedVersion(),
      system: device.system,
      model: device.model,
      locale: kIsWeb ? 'unknown' : Platform.localeName,
      timeZone: _timeZone(clock()),
      onDispose: storage.close,
      glance: _gatedGlance(clock, support, log),
      liveActivityHost: _platformLiveActivity(),
      flags: flags,
      flagStore: flagStore,
      ratingStore: support == null
          ? null
          : KeyValueRatingStore(
              FileKeyValueStore(File('${support.path}/rating.json')),
            ),
      reviewAsker: SystemReviewAsker(
        openUrl: openInBrowser,
        testBuild: buildProfile == BuildProfile.test,
        navigator: navigator,
      ),
      navigatorKey: navigator,
    );
  }

  /// Sample data, connected and past onboarding.
  ///
  /// The log holds meals that match the sample curve, and the nights'
  /// sleep is there as if imported from a health store. [startRoutes] opens
  /// a screen at launch (screenshots).
  factory AppDependencies.demo({
    Clock clock = systemClock,
    List<String> startRoutes = const [],
  }) {
    final demo = DemoGlucoseSource(
      clock: clock,
      // Meals in the sample curve land at local meal times.
      utcOffset: clock().timeZoneOffset,
    );
    return AppDependencies(
      clock: clock,
      catalog: SourceCatalog([_demoOption(demo)]),
      settings: InMemorySettingsStore(
        const AppSettings(
          activeSource: SourceId.demo,
          disclaimerAccepted: true,
          onboardingComplete: true,
        ),
      ),
      readings: InMemoryGlucoseRepository(),
      logs: InMemoryLogRepository(entries: demoMealLog(demo.model, clock())),
      // Sleep as a health store would share it, so the sleep shading,
      // the night's row and the Insights sleep line show too.
      activity: InMemoryActivityRepository(
        samples: demoSleepLog(demo.model, clock()),
      ),
      syncState: InMemorySyncStateStore(),
      startRoutes: startRoutes,
      // The widgets show the sample curve too, to try them without a
      // sensor.
      glance: _platformGlance(),
      liveActivityHost: _platformLiveActivity(),
      // Demo data never counts toward a rating ask; the Settings row
      // still opens the App Store.
      reviewAsker: SystemReviewAsker(openUrl: openInBrowser),
    );
  }

  final Clock clock;
  final SourceCatalog catalog;
  final SettingsStore settings;
  final GlucoseRepository readings;
  final LogRepository logs;
  final ActivityRepository activity;
  final SyncStateStore syncState;

  /// Glucose from Apple Health or Health Connect, synced as the secondary
  /// source whenever it is connected (see [ActiveSourceSync]); null where
  /// the phone has no health store.
  final GlucoseSource? healthGlucose;

  /// The Learn reads: bundled, or newer signed ones from the site.
  final ContentRepository content;

  /// Fetches newer Learn reads when the person allows it; null in demo
  /// mode and tests, which never touch the network.
  final ContentUpdater? contentUpdater;

  final LicenseLoader _loadLicenses;

  /// What the app is made of, so the open-source page lists only that.
  final ShippedSoftware shipped;
  Future<List<LicenseNotice>>? _licenses;

  /// The license notices for the open-source page, read once; a failed
  /// read is tried again next time.
  Future<List<LicenseNotice>> licenses() =>
      _licenses ??= _loadLicenses().catchError((Object e, StackTrace st) {
        _licenses = null;
        Error.throwWithStackTrace(e, st);
      });

  /// Which reads have been opened.
  final ReadProgressStore reads;

  /// Where finished workouts come from (Apple Health or Health Connect),
  /// or null where the phone has none.
  final WorkoutSource? workouts;

  /// Whether workouts are imported into the log.
  final WorkoutImportStore workoutImport;

  /// Where time asleep comes from, or null where the phone has no health
  /// store.
  final SleepSource? sleep;

  /// Whether sleep is imported.
  final WorkoutImportStore sleepImport;

  /// Where step counts come from, or null where the phone has no health
  /// store.
  final StepsSource? steps;

  /// Whether steps are imported.
  final WorkoutImportStore stepsImport;

  /// Where glucose can be saved (Apple Health or Health Connect), or null
  /// where the phone has no health store.
  final GlucoseExportTarget? exportTarget;

  /// Whether glucose is saved to [exportTarget], and what was saved.
  final WorkoutImportStore glucoseExport;

  /// Opens the system page where health access is changed; null where
  /// there is none.
  final Uri? healthAccessUrl;

  /// Opens the page where health access is changed, where it is not a
  /// link (Health Connect); null elsewhere.
  final Future<void> Function()? openHealthAccess;

  /// Shows the health store's one sheet for glucose, sleep, workouts and
  /// steps ("Choose in Apple Health" the first time); null where there is
  /// no such sheet.
  final Future<bool> Function()? askHealthReads;

  /// The health store's name ("Apple Health", "Health Connect"), or null
  /// where the phone has none: the From Apple Health group is hidden then.
  String? get healthStoreName =>
      catalog.byId(SourceId.health)?.name ??
      exportTarget?.name ??
      workouts?.name ??
      sleep?.name ??
      steps?.name;

  /// What has arrived from the health store, for Settings and Insights.
  late final HealthArrivalsCubit arrivals = HealthArrivalsCubit(
    readings: readings,
    activity: activity,
    logs: logs,
    settings: settings,
    clock: clock,
  );

  /// The primary's newest reading, for "LibreLinkUp · 2 min ago".
  late final NewestReadingCubit newest = NewestReadingCubit(
    readings: readings,
    settings: settings,
    clock: clock,
    tick: uiTick,
  );

  /// The "Save to Apple Health" switch, in Settings and after a source
  /// connects.
  late final GlucoseExportCubit export = GlucoseExportCubit(
    exporter: glucoseExporter,
    store: glucoseExport,
  );

  /// Opens a web link outside the app. Tests pass a recorder.
  final UrlOpener openUrl;

  /// Shows one of the app's own site pages in a sheet over the app.
  final PageOpener openPage;
  final DiagnosticsLog log;
  final String version;

  /// How often the active source syncs while the app runs; null for only
  /// at start, on connect and on resume.
  final Duration? syncEvery;

  /// How often screens move "now" forward (staleness, "2 min ago", the
  /// chart window); null in tests and flows, which drive time themselves.
  final Duration? uiTick;
  final Future<void> Function()? onDispose;

  /// Opens the share sheet for a glucose report PDF.
  final ReportSharer reportSharer;

  /// Opens a new support email, or the share sheet when there is no mail
  /// app.
  final SupportMailer supportMailer;

  /// The phone, for support reports: "iOS 18.1", "iPhone16,2", "en_GB",
  /// "CET, UTC+01:00". Fixed values in tests.
  final String system;
  final String model;
  final String locale;
  final String timeZone;

  /// What a support report says about the app and the phone.
  DeviceFacts get deviceFacts => DeviceFacts(
    appVersion: version,
    profile: flags.profile,
    system: system,
    model: model,
    locale: locale,
    timeZone: timeZone,
  );

  /// Where the app opens instead of its usual first screen: the first
  /// route is gone to, the rest pushed on top. Empty for the usual start.
  final List<String> startRoutes;

  /// Where the Home Screen and Lock Screen widgets get their snapshot.
  final GlancePublisher glance;

  /// Sends a new snapshot to the widgets whenever readings or settings
  /// change.
  late final GlanceFeed glanceFeed = GlanceFeed(
    readings: readings,
    settings: settings,
    publisher: glance,
    clock: clock,
    log: log,
  );

  /// The live glucose view on the Lock Screen and in the Dynamic Island.
  final LiveActivityHost liveActivityHost;

  /// Which features are on in this run of the app. Store defaults unless
  /// given (tests, demo mode).
  final FeatureFlags flags;

  /// Where a test build keeps the switches from Settings > Feature flags.
  final FeatureFlagStore flagStore;

  /// The router's root navigator, for notes shown from outside a screen
  /// (the test-build rating note).
  final GlobalKey<NavigatorState> navigatorKey;

  /// What the rating rules remember, on this phone only.
  final RatingStore ratingStore;

  /// Shows the system rating prompt and opens the App Store review page.
  final ReviewAsker reviewAsker;

  /// Counts active days and asks regulars for a rating at a good moment
  /// (see [RatingPrompter]). Versions count without the build
  /// number, so one release is one version.
  late final RatingPrompter rating = RatingPrompter(
    moments: RatingMoments(
      store: ratingStore,
      now: clock,
      version: version.split(' ').first,
    ),
    readings: readings,
    settings: settings,
    clock: clock,
    asker: reviewAsker,
    log: log,
  );

  /// Shows or ends the live view as the person's switch in Settings says.
  late final LiveActivityKeeper liveActivity = LiveActivityKeeper(
    settings: settings,
    host: liveActivityHost,
    feed: glanceFeed,
    log: log,
  );

  /// What a background wake-up does for the widgets: one sync of the
  /// primary source and of Apple Health glucose, then a new snapshot.
  late final WidgetRefresh widgetRefresh = WidgetRefresh(
    catalog: catalog,
    settings: settings,
    readings: readings,
    syncState: syncState,
    clock: clock,
    feed: glanceFeed,
    secondary: healthGlucose,
    log: log,
  );

  /// Syncs once and refreshes the widgets, for wake-ups while Steady is
  /// closed.
  Future<void> refreshWidgets({bool inFront = false}) =>
      widgetRefresh.run(inFront: inFront);

  /// What the analysis screens read, from the stores above.
  late final InsightsInputs insights = InsightsInputs(
    readings: readings,
    logs: logs,
    activity: activity,
    settings: settings,
    clock: clock,
  );

  late final ActiveSourceSync _sync = ActiveSourceSync(
    catalog: catalog,
    settings: settings,
    readings: readings,
    syncState: syncState,
    clock: clock,
    secondary: healthGlucose,
    log: log,
    every: syncEvery,
  );

  /// Keeps a year of the glucose source's readings on the phone, and all
  /// that the health store has: prunes at start and at most
  /// once a day after.
  late final GlucoseRetention retention = GlucoseRetention(
    readings: readings,
    clock: clock,
  );

  /// Prunes readings older than [glucoseRetention] when due; what was
  /// deleted or went wrong goes to the log.
  Future<void> pruneReadings() async {
    try {
      final n = await retention.run();
      if (n != null && n > 0) log.add('storage', 'pruned $n old readings');
    } on Object catch (e) {
      log.add('storage', 'prune failed: $e');
    }
  }

  /// Adds finished workouts to the log as activity, when turned on in
  /// Settings. Null where the phone has no health store.
  late final WorkoutImporter? workoutImporter = switch (workouts) {
    null => null,
    final source => WorkoutImporter(
      source: source,
      logs: logs,
      store: workoutImport,
      clock: clock,
    ),
  };

  /// Copies time asleep into [activity], when turned on in Settings. Null
  /// where the phone has no health store.
  late final SleepImporter? sleepImporter = switch (sleep) {
    null => null,
    final source => SleepImporter(
      source: source,
      activity: activity,
      store: sleepImport,
      clock: clock,
    ),
  };

  /// Copies hourly steps into [activity], when turned on in Settings.
  /// Null where the phone has no health store.
  late final StepsImporter? stepsImporter = switch (steps) {
    null => null,
    final source => StepsImporter(
      source: source,
      activity: activity,
      store: stepsImport,
      clock: clock,
    ),
  };

  /// Saves the active source's readings to the health store after each
  /// change, when turned on in Settings. Null where the phone has no
  /// health store.
  late final GlucoseExporter? glucoseExporter = switch (exportTarget) {
    null => null,
    final target => GlucoseExporter(
      target: target,
      readings: readings,
      settings: settings,
      store: glucoseExport,
      clock: clock,
    ),
  };

  /// Starts background work (sync, glucose export, workout, sleep and
  /// steps import). Called once by the app.
  void start() {
    _sync.start();
    glanceFeed.start();
    liveActivity.start();
    if (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
      // Whether the app is open comes from the system with each wake-up,
      // not from Flutter's lifecycle state (see [appInFront]).
      answerBackgroundRefresh(({required inFront, required reason}) {
        log.add(
          'widgets',
          'wake ($reason) with the app ${inFront ? 'open' : 'in the background'}',
        );
        return refreshWidgets(inFront: inFront);
      });
    }
    _exportChanges ??= readings.changes.listen(
      (_) => unawaited(exportGlucose()),
    );
    unawaited(exportGlucose());
    unawaited(pruneReadings());
    unawaited(importWorkouts());
    unawaited(importSleep());
    unawaited(importSteps());
    unawaited(updateContent());
  }

  /// Turns saving to the health store off, before a source starts showing
  /// another followed person; the person turns it on again for them.
  Future<void> stopSavingGlucose() async {
    if (!(await glucoseExport.read()).enabled) return;
    await glucoseExporter?.disable();
    log.add('export', 'saving turned off: another followed person');
  }

  /// Starts [id] over after it began showing another followed person:
  /// drops its stored readings and syncs it again (see
  /// [ActiveSourceSync.restart]).
  Future<void> restartSource(SourceId id) => _sync.restart(id);

  /// Fetches the active source, new workouts, sleep and steps again, e.g.
  /// on resume.
  Future<void> refresh() async {
    unawaited(liveActivity.resumed());
    unawaited(updateContent());
    unawaited(pruneReadings());
    await Future.wait([
      _sync.refresh(),
      importWorkouts(),
      importSleep(),
      importSteps(),
    ]);
    await exportGlucose();
  }

  StreamSubscription<TimeRange>? _exportChanges;

  /// Saves new readings to the health store when saving is on; failures
  /// go to the log and are tried again with the next change.
  Future<void> exportGlucose() async {
    final exporter = glucoseExporter;
    if (exporter == null) return;
    try {
      final r = await exporter.run();
      if (r.skipped || (r.ok && r.saved == 0)) return;
      log.add(
        'export',
        r.ok ? 'saved ${r.saved} readings' : 'save failed: ${r.error}',
      );
    } on Object catch (e) {
      log.add('export', 'save failed: $e');
    }
  }

  /// Checks the site for newer Learn reads when the person allows it (at
  /// most once a day); what happened goes to the log.
  Future<void> updateContent() async {
    final updater = contentUpdater;
    if (updater == null) return;
    try {
      if (!(await settings.read()).onlineReads) return;
      final r = await updater.run();
      if (r.outcome == ContentUpdateOutcome.tooSoon) return;
      log.add('reads', 'update: $r');
    } on Object catch (e) {
      log.add('reads', 'update failed: $e');
    }
  }

  /// Reads new steps when the import is on; failures go to the log.
  Future<void> importSteps() async {
    final importer = stepsImporter;
    if (importer == null) return;
    try {
      final r = await importer.run();
      if (r.skipped) return;
      log.add(
        'steps',
        r.ok ? 'read ${r.added} hours' : 'import failed: ${r.error}',
      );
    } on Object catch (e) {
      log.add('steps', 'import failed: $e');
    }
  }

  /// Reads new sleep when the import is on; failures go to the log.
  Future<void> importSleep() async {
    final importer = sleepImporter;
    if (importer == null) return;
    try {
      final r = await importer.run();
      if (r.skipped) return;
      log.add(
        'sleep',
        r.ok ? 'read ${r.added} blocks' : 'import failed: ${r.error}',
      );
    } on Object catch (e) {
      log.add('sleep', 'import failed: $e');
    }
  }

  /// Imports new workouts when the import is on; failures go to the log.
  Future<void> importWorkouts() async {
    final importer = workoutImporter;
    if (importer == null) return;
    try {
      final r = await importer.run();
      if (r.skipped) return;
      log.add(
        'workouts',
        r.ok ? 'added ${r.added}' : 'import failed: ${r.error}',
      );
    } on Object catch (e) {
      log.add('workouts', 'import failed: $e');
    }
  }

  Future<void> dispose() async {
    // Started first, so their timers stop with the widget tree.
    final closing = Future.wait([
      arrivals.close(),
      newest.close(),
      export.close(),
    ]);
    await _sync.stop();
    await liveActivity.stop();
    await glanceFeed.stop();
    await _exportChanges?.cancel();
    await glucoseExporter?.stop();
    await rating.dispose();
    await closing;
    await onDispose?.call();
  }
}

const _storageChannel = MethodChannel('steady/storage');

/// The widgets' channel on iOS and Android; nothing elsewhere (tests).
/// The real app's widgets: redrawn only as often as their refresh budget
/// allows while the app is not on screen (see [WidgetRedrawGate]).
GlancePublisher _gatedGlance(
  Clock clock,
  Directory? support,
  DiagnosticsLog log,
) => GatedGlancePublisher(
  inner: _platformGlance(),
  gate: WidgetRedrawGate(
    store: support == null
        ? InMemorySecretStore()
        : FileKeyValueStore(File('${support.path}/widget_redraws.json')),
    clock: clock,
  ),
  // From the system: Flutter's lifecycle state can say "resumed" while
  // the app is in the background (see [appInFront]).
  inFront: appInFront,
  log: log,
);

GlancePublisher _platformGlance() =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid)
    ? const ChannelGlancePublisher()
    : const NoopGlancePublisher();

/// The live view: a Live Activity on iOS, a quiet ongoing notification on
/// Android.
LiveActivityHost _platformLiveActivity() =>
    !kIsWeb && (Platform.isIOS || Platform.isAndroid)
    ? const ChannelLiveActivityHost()
    : const NoLiveActivityHost();

/// iOS: sets NSURLIsExcludedFromBackupKey on [dir] (see AppDelegate.swift).
/// Android excludes it in the manifest's backup rules instead.
Future<void> _excludeFromBackup(Directory dir, DiagnosticsLog log) async {
  if (kIsWeb || !Platform.isIOS) return;
  try {
    await _storageChannel.invokeMethod<void>('excludeFromBackup', dir.path);
  } on Object catch (e) {
    log.add('storage', 'backup exclusion failed: $e');
  }
}

/// Sources offered in the real app, best first.
List<SourceOption> _productionSources(
  Clock clock,
  HealthGlucoseSource? health,
  LibreLinkUpSource? libreLinkUp,
  Libre3BleSource? libre3,
) => [
  if (health != null) healthOption(health),
  if (libreLinkUp != null) libreLinkUpOption(libreLinkUp),
  if (libre3 != null) libre3Option(libre3),
  _demoOption(
    DemoGlucoseSource(
      clock: clock,
      utcOffset: clock().timeZoneOffset,
      connected: false,
    ),
  ),
];

/// Apple Health on iOS, Health Connect on Android; null elsewhere. Its
/// earlier connection is restored before the app starts syncing, and its
/// diagnostics go to the log.
Future<HealthGlucoseSource?> _healthSource(
  Clock clock,
  Directory? support,
  DiagnosticsLog log,
) async {
  if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return null;
  final store = support == null
      ? InMemorySecretStore()
      : FileKeyValueStore(File('${support.path}/source_flags.json'));
  final source = HealthGlucoseSource(
    gateway: PluginHealthGateway(
      appleSaver: saveGlucoseOverChannel,
      healthConnectRequester: requestHealthConnectPermissions,
      clock: clock,
    ),
    clock: clock,
    store: store,
  );
  try {
    await source.restore();
  } on Object catch (e) {
    log.add('health', 'restore failed: $e');
  }
  source.diagnostics.listen((d) => log.add('health', jsonEncode(d.toJson())));
  return source;
}

/// LibreLinkUp, signed in with the account kept in the Keychain or
/// Keystore. Only its diagnostics reach the log, and they hold no email,
/// password or token.
Future<LibreLinkUpSource> _libreLinkUpSource(
  Clock clock,
  DiagnosticsLog log,
) async {
  final source = LibreLinkUpSource(clock: clock, store: SecureSecretStore());
  try {
    await source.restore();
  } on Object catch (e) {
    log.add('librelinkup', 'restore failed: ${e.runtimeType}');
  }
  source.diagnostics.listen(
    (d) => log.add('librelinkup', jsonEncode(d.toJson())),
  );
  return source;
}

/// Libre 3 over Bluetooth, looking for the sensor paired earlier. Launch
/// does not wait for it. Its log lines name no sensor, account or key.
Libre3BleSource? _libre3Source(
  Clock clock,
  LibreLinkUpSource? libreLinkUp,
  DiagnosticsLog log,
) {
  if (kIsWeb || !Platform.isIOS) return null;
  void add(String message) => log.add('libre3', message);
  final source = createLibre3Source(
    clock: clock,
    store: SecureSecretStore(),
    libreLinkUp: libreLinkUp,
    log: add,
  );
  if (source == null) {
    add('not available in this build');
    return null;
  }
  unawaited(
    source.start().onError<Object>((e, _) => add('start: ${e.runtimeType}')),
  );
  return source;
}

/// What this build is for: `--dart-define=STEADY_PROFILE=test` for
/// TestFlight builds, `store` for the builds sent to App Review. Without
/// the define a release build is a store build and a debug build
/// (`flutter run`) a test build, so a forgotten define never shows test
/// features to App Review.
BuildProfile get buildProfile => _profileDefine.isEmpty
    ? (kReleaseMode ? BuildProfile.store : BuildProfile.test)
    : BuildProfile.parse(_profileDefine);

const _profileDefine = String.fromEnvironment('STEADY_PROFILE');

/// Whether LibreLinkUp is in the source list: when its flag is on, or
/// when the phone is already connected to it.
bool offerLibreLinkUp(FeatureFlags flags, SourceId? active) =>
    flags.isOn(SteadyFlags.libreLinkUp) || active == SourceId.libreLinkUp;

/// Whether a direct Libre 3 connection is in the source list: when it is
/// built in and its flag is on, or when it is the source in use.
bool offerLibre3(FeatureFlags flags, SourceId? active) =>
    SteadyFlags.libre3Ble.builtIn &&
    (flags.isOn(SteadyFlags.libre3Ble) || active == SourceId.libre3Ble);

/// One line for the diagnostics log, e.g.
/// `test build: librelinkup=on (changed)`.
String describeFlags(FeatureFlags flags) {
  final parts = [
    for (final f in flags.flags)
      '${f.key}=${f.builtIn ? (flags.isOn(f) ? 'on' : 'off') : 'not built'}'
          '${flags.isOverridden(f) ? ' (changed)' : ''}',
  ];
  return '${flags.profile.name} build: ${parts.join(', ')}';
}

/// How Apple Health or Health Connect is offered in onboarding's source
/// list. After onboarding it is connected on its own, next to any primary.
SourceOption healthOption(HealthGlucoseSource source) => SourceOption(
  source: source,
  name: source.gateway.platform.label,
  description:
      'Reads the glucose your sensor app saves to '
      '${source.gateway.platform.label}.',
  tag: 'Recommended',
);

/// How LibreLinkUp is offered in the source list.
SourceOption libreLinkUpOption(LibreLinkUpSource source) => SourceOption(
  source: source,
  name: 'LibreLinkUp',
  description:
      'Reads glucose shared with a LibreLinkUp follower account, about '
      'once a minute. Needs an internet connection.',
);

SourceOption _demoOption(DemoGlucoseSource source) => SourceOption(
  source: source,
  name: 'Sample data',
  description: 'A simulated curve to explore the app without a sensor.',
  tag: 'Demo',
);

/// The demo clock: the system clock, or with [startAt] (an ISO local
/// time such as `2026-11-30T18:40`) a clock that starts there and then
/// runs on, so screenshots show the same day whenever they are taken.
Clock demoClock(String? startAt, {Clock system = systemClock}) {
  final start = startAt == null ? null : DateTime.tryParse(startAt);
  if (start == null) return system;
  final offset = start.difference(system());
  return () => system().add(offset);
}

/// Makes [AppDependencies] available to the widget tree.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.dependencies, required super.child});

  final AppDependencies dependencies;

  static AppDependencies of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'No AppScope above this widget');
    return scope!.dependencies;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      dependencies != oldWidget.dependencies;
}

/// "CET, UTC+01:00": the zone's short name and its offset now.
String _timeZone(DateTime now) {
  final o = now.timeZoneOffset;
  final sign = o.isNegative ? '-' : '+';
  final m = o.inMinutes.abs();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${now.timeZoneName}, UTC$sign${two(m ~/ 60)}:${two(m % 60)}';
}
