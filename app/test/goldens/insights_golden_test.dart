@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' show Disclaimer;

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// One golden per Insights state, in dark; the main screen also in light
/// and at 1.6x text.
void main() {
  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(CupertinoApp),
      matchesGoldenFile('insights/$name.png'),
    );
  }

  Future<void> open(
    WidgetTester tester, {
    AppSettings settings = onboarded,
    Brightness brightness = Brightness.dark,
    double textScale = 1,
  }) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: settings),
      brightness: brightness,
      textScale: textScale,
    );
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byType(Disclaimer),
      300,
      // The page's list: the period picker above scrolls away.
      scrollable: find
          .descendant(
            of: find.byKey(const Key('page.scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(Disclaimer), const Offset(0, -600));
    await tester.pumpAndSettle();
  }

  for (final (name, b, scale) in [
    ('insights_dark', Brightness.dark, 1.0),
    ('insights_light', Brightness.light, 1.0),
    ('insights_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, brightness: b, textScale: scale);
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('insights lower half', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Previous week'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    await shot(tester, 'insights_patterns');
    await tester.unmountApp();
  });

  testWidgets('90 days, early estimate', (tester) async {
    await open(tester);
    await tester.tap(find.text('90 days'));
    await tester.pumpAndSettle();
    await shot(tester, 'insights_90d_early');
    await tester.scrollUntilVisible(
      find.byKey(const Key('insights.weeks')),
      200,
    );
    await tester.drag(
      find.byKey(const Key('insights.weeks')),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await shot(tester, 'insights_90d_weeks');
    await tester.unmountApp();
  });

  testWidgets('last week, a whole week', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Previous week'));
    await tester.pumpAndSettle();
    await shot(tester, 'insights_last_week');
    await tester.unmountApp();
  });

  testWidgets('share sheet', (tester) async {
    await open(tester, settings: onboarded.copyWith(reportName: 'Sam Example'));
    await tester.tapKey('insights.share');
    await shot(tester, 'insights_share_sheet');
    await tester.unmountApp();
  });

  testWidgets('mmol/L', (tester) async {
    await open(
      tester,
      settings: const AppSettings(
        activeSource: SourceId.demo,
        disclaimerAccepted: true,
        onboardingComplete: true,
        unit: GlucoseUnit.mmol,
      ),
    );
    await shot(tester, 'insights_mmol');
    await tester.unmountApp();
  });

  testWidgets('no data', (tester) async {
    await open(
      tester,
      settings: const AppSettings(
        disclaimerAccepted: true,
        onboardingComplete: true,
      ),
    );
    await shot(tester, 'insights_empty');
    await tester.unmountApp();
  });

  testWidgets('what is GMI', (tester) async {
    await open(tester);
    await tester.tapKey('insights.metric.gmi');
    await shot(tester, 'insights_info_gmi');
    await tester.unmountApp();
  });

  testWidgets('a failed share', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        sharer: _FailingSharer(),
      ),
    );
    await tester.tap(find.text('Insights'));
    await tester.pumpAndSettle();
    await tester.tapKey('insights.share');
    await tester.tapKey('share.confirm');
    final banner = find.byKey(const Key('insights.shareError'));
    await tester.pumpUntil(() => banner.evaluate().isNotEmpty);
    await shot(tester, 'insights_share_failed');
    await tester.unmountApp();
  });
}

final class _FailingSharer implements ReportSharer {
  @override
  Future<bool> share(
    List<int> bytes, {
    required String fileName,
    required String subject,
  }) => Future.error(StateError('no share sheet'));
}
