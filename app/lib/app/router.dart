import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import '../features/diagnostics/diagnostics_screen.dart';
import '../features/settings/feature_flags_screen.dart';
import '../features/insights/insights_tab.dart';
import '../features/learn/about_screens.dart';
import '../features/learn/library_screen.dart';
import '../features/learn/snack_screen.dart';
import '../features/log/log_sheet.dart';
import '../features/log/sheet_page.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/settings/open_source_screen.dart';
import '../features/settings/range_about_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/settings/target_range_screen.dart';
import '../features/shell/tab_shell.dart';
import '../features/sources/setup_screen.dart';
import '../features/sources/sources_screen.dart';
import '../features/support/support_screen.dart';
import '../features/today/today_tab.dart';
import 'dependencies.dart';
import 'report_renderer.dart';
import 'routes.dart';

/// Builds the app's router. Feature pieces add their screens here: a tab
/// replaces its `*_tab.dart` file, a pushed screen adds a [GoRoute].
///
/// Until onboarding is complete every location redirects to the welcome
/// flow; after it, the welcome flow redirects to Today.
GoRouter buildRouter({
  required AppDependencies deps,
  required SettingsCubit settings,
  required SourcesCubit sources,
}) {
  bool onboarded() => settings.state.onboardingComplete;

  return GoRouter(
    navigatorKey: deps.navigatorKey,
    initialLocation: !onboarded()
        ? Routes.welcome
        : deps.startRoutes.firstOrNull ?? Routes.today,
    refreshListenable: _StreamListenable(
      settings.stream.map((s) => s.onboardingComplete).distinct(),
    ),
    redirect: (context, state) {
      final inWelcome = state.matchedLocation.startsWith(Routes.welcome);
      if (!onboarded() && !inWelcome) return Routes.welcome;
      if (onboarded() && inWelcome) return Routes.today;
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.welcome,
        pageBuilder: (context, state) => CupertinoPage(
          child: BlocProvider(
            create: (_) => OnboardingCubit(
              store: deps.settings,
              initial: settings.state.settings,
            ),
            child: const OnboardingScreen(),
          ),
        ),
        routes: [
          GoRoute(
            path: 'setup/:id',
            pageBuilder: (context, state) =>
                CupertinoPage(child: _setup(sources, state)),
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => TabShell(shell: shell),
        branches: [
          _tab(
            Routes.today,
            BlocProvider(
              create: (_) => TodayCubit(
                readings: deps.readings,
                logs: deps.logs,
                settings: deps.settings,
                catalog: deps.catalog,
                clock: deps.clock,
                activity: deps.activity,
                tick: deps.uiTick,
              ),
              child: const TodayTab(),
            ),
          ),
          _insights(deps),
          _settings(deps, sources),
        ],
      ),
      GoRoute(
        path: '/read/:id',
        pageBuilder: (context, state) => CupertinoPage(
          child: _library(
            deps,
            SnackScreen(snackId: state.pathParameters['id']!),
          ),
        ),
      ),
      GoRoute(
        path: Routes.logNew,
        pageBuilder: (context, state) {
          final kind = LogKind.values
              .asNameMap()[state.uri.queryParameters['kind']];
          final at = int.tryParse(state.uri.queryParameters['at'] ?? '');
          return _logSheet(
            state,
            deps,
            (c) => c.startNew(
              kind: kind ?? LogKind.meal,
              time: at == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
            ),
          );
        },
      ),
      GoRoute(
        path: '/log/entry/:id',
        pageBuilder: (context, state) => _logSheet(
          state,
          deps,
          (c) => c.startEdit(state.pathParameters['id']!),
        ),
      ),
    ],
  );
}

/// Gives [child] the Library: the reads and which ones were opened.
Widget _library(AppDependencies deps, Widget child) => BlocProvider(
  create: (_) => LibraryCubit(content: deps.content, reads: deps.reads)..load(),
  child: child,
);

/// The open-source page and a component's license; the notices are read
/// once per app run (see [AppDependencies.licenses]).
Widget _openSource(AppDependencies deps, Widget child) => BlocProvider(
  create: (_) =>
      OpenSourceCubit(load: deps.licenses, shipped: deps.shipped)..start(),
  child: child,
);

GoRoute _openSourcePackage(AppDependencies deps) => GoRoute(
  path: ':name',
  pageBuilder: (context, state) => CupertinoPage(
    child: _openSource(
      deps,
      OpenSourcePackageScreen(name: state.pathParameters['name']!),
    ),
  ),
);

Widget _setup(SourcesCubit sources, GoRouterState state) => BlocProvider(
  create: (_) => sources.startSetup(SourceId(state.pathParameters['id']!)),
  child: const SetupScreen(),
);

/// The Settings tab and the screens pushed from it; the tab bar stays.
StatefulShellBranch _settings(
  AppDependencies deps,
  SourcesCubit sources,
) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: Routes.settings,
      pageBuilder: (context, state) => NoTransitionPage(
        child: _library(
          deps,
          MultiBlocProvider(
            providers: [
              BlocProvider(
                create: (_) => WorkoutImportCubit(
                  importer: deps.workoutImporter,
                  store: deps.workoutImport,
                ),
              ),
              BlocProvider(
                create: (_) => SleepImportCubit(
                  importer: deps.sleepImporter,
                  store: deps.sleepImport,
                ),
              ),
              BlocProvider(
                create: (_) => StepsImportCubit(
                  importer: deps.stepsImporter,
                  store: deps.stepsImport,
                ),
              ),
              BlocProvider(
                create: (_) => LiveActivityCubit(
                  settings: deps.settings,
                  host: deps.liveActivityHost,
                ),
              ),
              BlocProvider(
                create: (_) => GlucoseExportCubit(
                  exporter: deps.glucoseExporter,
                  store: deps.glucoseExport,
                ),
              ),
            ],
            child: const SettingsScreen(),
          ),
        ),
      ),
      routes: [
        GoRoute(
          path: 'library',
          pageBuilder: (context, state) =>
              CupertinoPage(child: _library(deps, const LibraryScreen())),
          routes: [
            GoRoute(
              path: 'about',
              pageBuilder: (context, state) =>
                  CupertinoPage(child: _library(deps, const AboutScreen())),
            ),
            GoRoute(
              path: 'methodology',
              pageBuilder: (context, state) => CupertinoPage(
                child: _library(deps, const MethodologyScreen()),
              ),
            ),
          ],
        ),
        GoRoute(
          path: 'opensource',
          pageBuilder: (context, state) =>
              CupertinoPage(child: _openSource(deps, const OpenSourceScreen())),
          routes: [
            GoRoute(
              path: 'flutter-engine',
              pageBuilder: (context, state) => CupertinoPage(
                child: _openSource(deps, const OpenSourceEngineScreen()),
              ),
              routes: [_openSourcePackage(deps)],
            ),
            _openSourcePackage(deps),
          ],
        ),
        GoRoute(
          path: 'range',
          pageBuilder: (context, state) =>
              const CupertinoPage(child: TargetRangeScreen()),
          routes: [
            GoRoute(
              path: 'about',
              pageBuilder: (context, state) =>
                  const CupertinoPage(child: RangeAboutScreen()),
            ),
          ],
        ),
        GoRoute(
          path: 'sources',
          pageBuilder: (context, state) =>
              const CupertinoPage(child: SourcesScreen()),
          routes: [
            GoRoute(
              path: 'setup/:id',
              pageBuilder: (context, state) =>
                  CupertinoPage(child: _setup(sources, state)),
            ),
          ],
        ),
        GoRoute(
          path: 'diagnostics',
          // Test builds only; people using a store build send the log
          // through Send feedback.
          redirect: (_, _) => deps.flags.editable ? null : Routes.settings,
          pageBuilder: (context, state) => CupertinoPage(
            child: BlocProvider(
              create: (_) => DiagnosticsCubit(
                catalog: deps.catalog,
                settings: deps.settings,
                readings: deps.readings,
                log: deps.log,
                clock: deps.clock,
                syncState: deps.syncState,
              )..refresh(),
              child: const DiagnosticsScreen(),
            ),
          ),
        ),
        GoRoute(
          path: 'support',
          pageBuilder: (context, state) => CupertinoPage(
            child: BlocProvider(
              create: (_) => SupportCubit(
                device: deps.deviceFacts,
                mailer: deps.supportMailer,
                settings: deps.settings,
                catalog: deps.catalog,
                log: deps.log,
                clock: deps.clock,
              )..start(),
              child: const SupportScreen(),
            ),
          ),
        ),
        GoRoute(
          path: 'flags',
          // Store builds have no such screen.
          redirect: (_, _) => deps.flags.editable ? null : Routes.settings,
          pageBuilder: (context, state) => CupertinoPage(
            child: BlocProvider(
              create: (_) =>
                  FeatureFlagsCubit(active: deps.flags, store: deps.flagStore),
              child: const FeatureFlagsScreen(),
            ),
          ),
        ),
      ],
    ),
  ],
);

/// The Insights tab, which also shares the glucose report.
StatefulShellBranch _insights(AppDependencies deps) {
  final render = systemReportRenderer();
  String? sourceName(SourceId? id) => deps.catalog.byId(id)?.name;
  return StatefulShellBranch(
    routes: [
      GoRoute(
        path: Routes.insights,
        pageBuilder: (context, state) {
          final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
          return NoTransitionPage(
            child: MultiBlocProvider(
              providers: [
                BlocProvider(
                  create: (_) =>
                      InsightsCubit(inputs: deps.insights, use24h: use24h)
                        ..start(),
                ),
                BlocProvider(
                  create: (_) => ReportCubit(
                    inputs: deps.insights,
                    render: render,
                    sharer: deps.reportSharer,
                    sourceName: sourceName,
                    use24h: use24h,
                  ),
                ),
              ],
              child: const InsightsTab(),
            ),
          );
        },
      ),
    ],
  );
}

Page<void> _logSheet(
  GoRouterState state,
  AppDependencies deps,
  Future<void> Function(LogEditorCubit) start,
) => SheetPage<void>(
  key: state.pageKey,
  builder: (context, controller) => BlocProvider(
    create: (_) {
      final c = LogEditorCubit(logs: deps.logs, clock: deps.clock);
      unawaited(start(c));
      return c;
    },
    child: LogSheet(scrollController: controller),
  ),
);

StatefulShellBranch _tab(String path, Widget child) => StatefulShellBranch(
  routes: [
    GoRoute(
      path: path,
      pageBuilder: (context, state) => NoTransitionPage(child: child),
    ),
  ],
);

/// Adapts a stream to the [Listenable] go_router refreshes on.
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
