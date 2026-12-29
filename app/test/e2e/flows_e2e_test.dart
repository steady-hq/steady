@Tags(['e2e'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/flows/insights_flows.dart';
import '../../integration_test/flows/learn_flows.dart';
import '../../integration_test/flows/data_sources_flow.dart';
import '../../integration_test/flows/feature_flags_flow.dart';
import '../../integration_test/flows/glucose_export_flow.dart';
import '../../integration_test/flows/health_history_flow.dart';
import '../../integration_test/flows/health_source_flow.dart';
import '../../integration_test/flows/libre3_flow.dart';
import '../../integration_test/flows/librelinkup_flow.dart';
import '../../integration_test/flows/log_flows.dart';
import '../../integration_test/flows/range_flows.dart';
import '../../integration_test/flows/rating_flow.dart';
import '../../integration_test/flows/shell_flows.dart';
import '../../integration_test/flows/support_flow.dart';
import '../../integration_test/flows/today_flows.dart';
import '../../integration_test/flows/widget_flows.dart';
import '../../integration_test/flows/workout_import_flow.dart';

/// Headless end-to-end: the same flows as `integration_test/`, run under
/// `flutter test` so CI exercises whole-app behaviour on every push.
void main() {
  testWidgets('first run to Home', onPhone(firstRunToHome));
  testWidgets('switch units', onPhone(switchUnits));
  testWidgets('help pages', onPhone(helpPages));
  testWidgets('about Steady in the Library', onPhone(aboutSteadyInLibrary));
  testWidgets('connect the demo source', onPhone(connectDemoSource));
  testWidgets('choose a target range', onPhone(chooseTargetRange));
  testWidgets('browse insights by week', onPhone(browseInsights));
  testWidgets('share a glucose report', onPhone(shareGlucoseReport));
  testWidgets('new reads from the site', onPhone(newReadsFromTheSite));
  testWidgets(
    'read in context and in the Library',
    onPhone(readInContextAndLibrary),
  );
  testWidgets(
    'see the live value and scrub the day',
    onPhone(seeLiveValueAndScrubDay),
  );
  test('connect Apple Health', healthSourceFlow);
  testWidgets(
    'send feedback and report an issue',
    onPhone(sendFeedbackAndReportIssue),
  );
  testWidgets('switch feature flags', onPhone(switchFeatureFlags));
  testWidgets('connect LibreLinkUp', onPhone(connectLibreLinkUp));
  testWidgets('connect a Libre 3 sensor', onPhone(connectLibre3));
  testWidgets(
    'choose the followed LibreLinkUp person',
    onPhone(chooseLibreLinkUpPerson),
  );
  testWidgets(
    'choosing another LibreLinkUp person stops saving to Apple Health',
    onPhone(chooseLibreLinkUpPersonWhileSaving),
  );
  testWidgets(
    'glucose source and Apple Health',
    onPhone(glucoseSourceAndAppleHealth),
  );
  testWidgets('all of the Apple Health history', onPhone(wholeHealthHistory));
  testWidgets('log a meal from Home', onPhone(logMealFromHome));
  testWidgets(
    'log, edit and delete an activity',
    onPhone(logActivityEditAndDelete),
  );
  testWidgets('browse past days on Home', onPhone(browsePastDaysOnHome));
  testWidgets(
    'import workouts from Apple Health',
    onPhone(importWorkoutsFromHealth),
  );
  testWidgets('import sleep from Apple Health', onPhone(importSleepFromHealth));
  testWidgets('import steps from Apple Health', onPhone(importStepsFromHealth));
  testWidgets('widgets follow Home', onPhone(widgetsFollowHome));
  testWidgets(
    'widgets update in the background',
    onPhone(widgetsUpdateInBackground),
  );
  testWidgets(
    'live reading follows Settings',
    onPhone(liveReadingFollowsSettings),
  );
  testWidgets('save glucose to Apple Health', onPhone(saveGlucoseToHealth));
  testWidgets('ask regulars for a rating', onPhone(askRegularsForRating));
}

/// Runs [flow] on a small phone screen (360 x 600 points), like the space
/// left between the system bars on the emulator in CI, so a flow that only
/// works on the default 800 x 600 test window, where long pages wrap less,
/// fails here first.
Future<void> Function(WidgetTester) onPhone(
  Future<void> Function(WidgetTester) flow,
) => (tester) async {
  tester.view.physicalSize = const Size(360, 600) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await flow(tester);
};
