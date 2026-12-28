import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations;
import 'package:go_router/go_router.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../l10n/gen/app_localizations.dart';
import 'dependencies.dart';
import 'router.dart';

/// The app root: owns the shell Cubits and the router, applies the theme
/// and localizations. [brightness] overrides the platform's, for goldens.
class SteadyApp extends StatefulWidget {
  const SteadyApp({super.key, required this.dependencies, this.brightness});

  final AppDependencies dependencies;
  final Brightness? brightness;

  @override
  State<SteadyApp> createState() => _SteadyAppState();
}

class _SteadyAppState extends State<SteadyApp> with WidgetsBindingObserver {
  late final AppDependencies deps = widget.dependencies;
  late final SettingsCubit settings = SettingsCubit(
    store: deps.settings,
    catalog: deps.catalog,
  );
  late final SourcesCubit sources = SourcesCubit(
    catalog: deps.catalog,
    settings: deps.settings,
    log: deps.log,
    beforePersonChosen: (_) => deps.stopSavingGlucose(),
    onPersonChosen: deps.restartSource,
  );

  /// "Choose in Apple Health": the first time one sheet for everything
  /// Steady reads, then the system settings.
  late final HealthChoiceCubit healthChoice = HealthChoiceCubit(
    sources: sources,
    available: deps.healthStoreName != null,
    reads: <HealthRead>[
      if (deps.stepsImporter case final i?)
        (store: deps.stepsImport, enable: i.enable),
      if (deps.workoutImporter case final i?)
        (store: deps.workoutImport, enable: i.enable),
      if (deps.sleepImporter case final i?)
        (store: deps.sleepImport, enable: i.enable),
    ],
    askAll: deps.askHealthReads,
    openSettings:
        deps.openHealthAccess ??
        switch (deps.healthAccessUrl) {
          null => null,
          final url => () async {
            await deps.openUrl(url);
          },
        },
    log: deps.log,
  );
  GoRouter? _router;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    deps.start();
    unawaited(deps.rating.opened());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        deps.refresh();
        // Access may have changed in the system settings meanwhile.
        unawaited(deps.export.checkAccess());
        unawaited(deps.arrivals.refresh());
        unawaited(deps.rating.opened());
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        deps.rating.closed();
      case _:
    }
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router?.dispose();
    settings.close();
    healthChoice.close();
    sources.close();
    deps.dispose();
    super.dispose();
  }

  /// Pushes the start routes after the first one (see
  /// [AppDependencies.startRoutes]) once the first screen is up.
  GoRouter _openStart(GoRouter router) {
    final more = widget.dependencies.startRoutes.skip(1).toList();
    if (more.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final route in more) {
          unawaited(router.push<void>(route));
        }
      });
    }
    return router;
  }

  @override
  Widget build(BuildContext context) {
    final brightness =
        widget.brightness ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final theme = SteadyThemeData.forBrightness(brightness);
    return AppScope(
      dependencies: deps,
      child: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: settings),
          BlocProvider.value(value: sources),
          BlocProvider.value(value: healthChoice),
          BlocProvider.value(value: deps.arrivals),
          BlocProvider.value(value: deps.newest),
          BlocProvider.value(value: deps.export),
        ],
        child: BlocBuilder<SettingsCubit, SettingsState>(
          buildWhen: (a, b) => a.loaded != b.loaded,
          builder: (context, state) {
            if (!state.loaded) {
              return ColoredBox(color: theme.colors.background);
            }
            final router = _router ??= _openStart(
              buildRouter(deps: deps, settings: settings, sources: sources),
            );
            return CupertinoApp.router(
              title: 'Steady',
              debugShowCheckedModeBanner: false,
              theme: theme.cupertino,
              routerConfig: router,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              // Black behind every page, as on iOS: it shows around a page
              // that a sheet (the log sheet) pushes back.
              // The status bar style is set for every frame, because a sheet
              // turns the bar's icons white and nothing else turns them back.
              builder: (context, child) =>
                  AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle(
                      statusBarBrightness: brightness,
                      statusBarIconBrightness: brightness == Brightness.light
                          ? Brightness.dark
                          : Brightness.light,
                    ),
                    child: ColoredBox(
                      color: const Color(0xFF000000),
                      child: SteadyTheme(data: theme, child: child!),
                    ),
                  ),
            );
          },
        ),
      ),
    );
  }
}
