import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'app/background_channel.dart';
import 'app/dependencies.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SteadyApp(dependencies: await AppDependencies.fromEnvironment()));
}

/// Run by a short-lived engine with no screen when the phone wakes Steady
/// in the background, for new glucose in Apple Health or a background app
/// refresh (BackgroundWake in AppDelegate.swift, RefreshJob on Android):
/// one sync of the active source, a new snapshot for the widgets and the
/// live reading, then done.
@pragma('vm:entry-point')
Future<void> backgroundRefresh() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppDependencies? deps;
  try {
    deps = await AppDependencies.production(restoreBackgroundLog: false);
    deps.log.add('widgets', 'wake in a background copy of the app');
    await deps.refreshWidgets().timeout(const Duration(seconds: 20));
  } on Object catch (e) {
    deps?.log.add('widgets', 'background refresh failed: $e');
  } finally {
    await deps?.dispose();
    await reportBackgroundDone();
  }
}
