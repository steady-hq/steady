@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import '../../integration_test/flows/e2e_dependencies.dart';
import '../../integration_test/flows/flow_helpers.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

/// Send feedback: each screen state.
void main() {
  const onboarded = AppSettings(
    activeSource: SourceId.demo,
    disclaimerAccepted: true,
    onboardingComplete: true,
  );

  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(CupertinoApp),
    matchesGoldenFile('support/$name.png'),
  );

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    MailOutcome outcome = MailOutcome.sent,
  }) async {
    await usePhoneSurface(tester);
    final deps = fakeDependencies(
      settings: onboarded,
      mailer: RecordingMailer(outcome: outcome),
    );
    deps.log
      ..add('storage', 'opened db')
      ..add('sync', 'Sample data: 288 new readings')
      ..add('source', 'Sample data connected');
    await tester.pumpSteadyApp(
      dependencies: deps,
      brightness: brightness,
      textScale: textScale,
    );
    await tester.tapKey('tab.settings');
    await reveal(tester, find.byKey(const Key('settings.contact')));
    await tester.tapKey('settings.contact');
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('support.message')),
        matching: find.byType(EditableText),
      ),
      text,
    );
    await tester.pumpAndSettle();
    // Close the keyboard focus so the caret does not blink into the shot.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  for (final (name, b, scale) in [
    ('contact', Brightness.dark, 1.0),
    ('contact_light', Brightness.light, 1.0),
    ('contact_large', Brightness.dark, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, brightness: b, textScale: scale);
      await shot(tester, name);
      await tester.unmountApp();
    });
  }

  testWidgets('written, log on', (tester) async {
    await open(tester);
    await type(tester, 'The chart stays empty after I open the app.');
    await tester.tapKey('support.log');
    await shot(tester, 'filled');
    await tester.unmountApp();
  });

  testWidgets('sent', (tester) async {
    await open(tester);
    await type(tester, 'Love the week view.');
    await tester.tapKey('support.send');
    await shot(tester, 'sent');
    await tester.unmountApp();
  });

  testWidgets('no mail app: share instead', (tester) async {
    await open(tester, outcome: MailOutcome.unavailable);
    await type(tester, 'Sync stopped.');
    await tester.tapKey('support.send');
    await tester.ensureVisible(find.byKey(const Key('support.fallback')));
    await tester.pumpAndSettle();
    await shot(tester, 'fallback');
    await tester.unmountApp();
  });

  testWidgets("what's included", (tester) async {
    await open(tester);
    await type(tester, 'Sync stopped.');
    await tester.tapKey('support.log');
    await tester.tapKey('support.settings');
    await tester.tapKey('support.preview');
    await shot(tester, 'preview');
    await tester.unmountApp();
  });

  testWidgets("what's included: message only", (tester) async {
    await open(tester);
    await tester.tapKey('support.device');
    await tester.tapKey('support.preview');
    await shot(tester, 'preview_message_only');
    await tester.unmountApp();
  });

  testWidgets('typing: the keyboard is up', (tester) async {
    await open(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('support.message')),
        matching: find.byType(EditableText),
      ),
    );
    await tester.pumpAndSettle();
    // A keyboard of an iPhone's height covers the tab bar.
    tester.view.viewInsets = FakeViewPadding(bottom: 336 * 3);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tabs')), findsNothing);
    expect(find.byKey(const Key('support.send')).hitTestable(), findsOneWidget);
    // Only the button stays above the keyboard, without its caption.
    expect(find.byKey(const Key('support.next')), findsNothing);
    await shot(tester, 'keyboard');
    // A drag on the page puts the keyboard away.
    await tester.drag(
      find.byKey(const Key('page.scroll')),
      const Offset(0, -40),
    );
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context?.widget is EditableText,
      isFalse,
    );
    tester.view.resetViewInsets();
    await tester.unmountApp();
  });
}
