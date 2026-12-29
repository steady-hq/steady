import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:source_health/source_health.dart';
import 'package:steady/app/licenses.dart';
import 'package:steady_features/steady_features.dart';

import 'flows/insights_flows.dart';
import 'flows/learn_flows.dart';
import 'flows/data_sources_flow.dart';
import 'flows/feature_flags_flow.dart';
import 'flows/glucose_export_flow.dart';
import 'flows/health_history_flow.dart';
import 'flows/health_source_flow.dart';
import 'flows/libre3_flow.dart';
import 'flows/librelinkup_flow.dart';
import 'flows/log_flows.dart';
import 'flows/range_flows.dart';
import 'flows/rating_flow.dart';
import 'flows/shell_flows.dart';
import 'flows/support_flow.dart';
import 'flows/today_flows.dart';
import 'flows/widget_flows.dart';
import 'flows/workout_import_flow.dart';

/// Device end-to-end tests: `flutter test integration_test` with a
/// simulator, emulator or phone attached. Every flow here also runs
/// headless from `test/e2e/`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('first run to Home', firstRunToHome);
  testWidgets('switch units', switchUnits);
  testWidgets('help pages', helpPages);
  testWidgets('new reads from the site', newReadsFromTheSite);
  // The app's license screen reads LicenseRegistry, which the engine fills
  // from the bundled NOTICES.Z. Test bindings never load it, so read the
  // file the build ships directly.
  test('the build ships the licenses of its packages', () async {
    final bytes = await rootBundle.load('NOTICES.Z');
    final notices = utf8.decode(gzip.decode(bytes.buffer.asUint8List()));
    for (final name in ['flutter_bloc', 'go_router', 'bloc']) {
      expect(notices, contains(RegExp('^$name\$', multiLine: true)));
    }
    // The page keeps only what this build is made of.
    final entries = [
      for (final raw in notices.split('\n${'-' * 80}\n'))
        if (raw.indexOf('\n\n') case final i when i > 0)
          (
            packages: raw.substring(0, i).split('\n'),
            text: raw.substring(i + 2),
          ),
    ];
    final shipped = shippedSoftware();
    final catalog = OpenSourceCatalog.from(entries, shipped);
    expect(catalog.packages.map((p) => p.name), contains('flutter_bloc'));
    expect(
      catalog.packages.map((p) => p.name).toSet().difference(shipped.packages),
      isEmpty,
    );
    expect(catalog.byName('mocktail'), isNull);
  });
  testWidgets('about Steady in the Library', aboutSteadyInLibrary);
  testWidgets('connect the demo source', connectDemoSource);
  testWidgets('choose a target range', chooseTargetRange);
  testWidgets('browse insights', browseInsights);
  testWidgets('share a glucose report', shareGlucoseReport);
  testWidgets('read in context and in the Library', readInContextAndLibrary);
  testWidgets('see the live value and scrub the day', seeLiveValueAndScrubDay);
  testWidgets('log a meal from Home', logMealFromHome);
  testWidgets('log, edit and delete an activity', logActivityEditAndDelete);
  testWidgets('browse past days on Home', browsePastDaysOnHome);
  testWidgets('import workouts from Apple Health', importWorkoutsFromHealth);
  testWidgets('import sleep from Apple Health', importSleepFromHealth);
  testWidgets('import steps from Apple Health', importStepsFromHealth);
  testWidgets('widgets follow Home', widgetsFollowHome);
  testWidgets('widgets update in the background', widgetsUpdateInBackground);
  testWidgets('live reading follows Settings', liveReadingFollowsSettings);
  testWidgets('save glucose to Apple Health', saveGlucoseToHealth);
  testWidgets('ask regulars for a rating', askRegularsForRating);
  test('connect Apple Health', healthSourceFlow);
  testWidgets('send feedback and report an issue', sendFeedbackAndReportIssue);
  testWidgets('switch feature flags', switchFeatureFlags);
  testWidgets('connect LibreLinkUp', connectLibreLinkUp);
  testWidgets('connect a Libre 3 sensor', connectLibre3);
  testWidgets(
    'choose the followed LibreLinkUp person',
    chooseLibreLinkUpPerson,
  );
  testWidgets(
    'choosing another LibreLinkUp person stops saving to Apple Health',
    chooseLibreLinkUpPersonWhileSaving,
  );
  testWidgets('glucose source and Apple Health', glucoseSourceAndAppleHealth);
  testWidgets('all of the Apple Health history', wholeHealthHistory);

  // Device only: the real plugin answers on this phone or emulator. No
  // permission sheet is shown, so it runs unattended.
  test('the health store answers an availability check', () async {
    final availability = await PluginHealthGateway().availability();
    expect(availability, isA<HealthAvailability>());
  });
}
