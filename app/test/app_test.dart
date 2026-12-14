import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_data/steady_data.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' show PrimaryButton;
import 'package:steady/app/dependencies.dart';
import 'package:steady/app/links.dart';
import 'package:steady/app/routes.dart';
import 'package:steady/features/settings/target_range_screen.dart';
import 'package:steady/features/settings/settings_screen.dart';

import '../integration_test/flows/e2e_dependencies.dart';

import 'package:steady/app/app.dart';

import 'helpers/fakes.dart';
import 'helpers/pump_app.dart';
import 'helpers/scripted_source.dart';

void main() {
  testWidgets('a fresh install starts on welcome, and back works', (
    tester,
  ) async {
    await tester.pumpSteadyApp();
    expect(find.byKey(const Key('onboarding.start')), findsOneWidget);
    expect(find.byKey(const Key('tabs')), findsNothing);
    expect(find.byKey(const Key('onboarding.curve')), findsOneWidget);
    await tester.tapKey('onboarding.start');
    expect(find.text('What you will see'), findsOneWidget);
    await tester.tapKey('onboarding.tour.continue');
    expect(find.text('Before you start'), findsOneWidget);
    expect(find.textContaining('not a medical device'), findsOneWidget);
    await tester.tapKey('onboarding.back');
    expect(find.text('What you will see'), findsOneWidget);
    await tester.tapKey('onboarding.back');
    expect(find.byKey(const Key('onboarding.start')), findsOneWidget);
    expect(find.byKey(const Key('onboarding.back')), findsNothing);
    await tester.unmountApp();
  });

  testWidgets('an accepted disclaimer resumes at units', (tester) async {
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: const AppSettings(disclaimerAccepted: true),
      ),
    );
    expect(find.text('Glucose units'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('onboarded starts on Home and switches tabs', (tester) async {
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    final tabs = find.byKey(const Key('tabs'));
    expect(
      [
        for (final label in ['Home', 'Insights', 'Settings'])
          find
              .descendant(of: tabs, matching: find.text(label))
              .evaluate()
              .length,
      ],
      [1, 1, 1],
    );
    expect(
      find.descendant(of: tabs, matching: find.text('History')),
      findsNothing,
    );
    expect(
      find.descendant(of: tabs, matching: find.text('Learn')),
      findsNothing,
    );

    // Home is titled by the date and spoken as Home.
    expect(find.byKey(const Key('today.readout')), findsOneWidget);
    expect(find.text('MONDAY 30 NOVEMBER'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Home, Monday 30 November')),
      findsOneWidget,
    );

    await tester.tapKey('tab.insights');
    expect(find.text('Insights'), findsNWidgets(2)); // title and tab label
    await tester.tapKey('tab.settings');
    expect(find.text('Settings'), findsNWidgets(2));
    expect(find.byKey(const Key('settings.source')), findsOneWidget);
    // Settings is a tab, not a pushed page: nothing to go back to.
    expect(find.byKey(const Key('page.back')), findsNothing);
    await tester.tapKey('tab.home');
    expect(find.byKey(const Key('today.readout')), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('Settings shows no back button while a page slides over it', (
    tester,
  ) async {
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapKey('tab.settings');
    final settings = find.byType(SettingsScreen);
    void noBackOnSettings() {
      for (final key in ['page.back', 'page.back.pinned']) {
        expect(
          find.descendant(
            of: settings,
            matching: find.byKey(Key(key), skipOffstage: false),
            skipOffstage: false,
          ),
          findsNothing,
        );
      }
    }

    Future<void> everyFrame() async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        noBackOnSettings();
      }
      await tester.pumpAndSettle();
      noBackOnSettings();
    }

    noBackOnSettings();
    await tester.tap(find.byKey(const Key('settings.range')));
    await everyFrame();

    // The pushed page has its back button on the title's line.
    final back = tester.getRect(find.byKey(const Key('page.back')));
    final title = tester.getRect(find.text('Target range'));
    expect((back.center.dy - title.center.dy).abs(), lessThan(4));
    expect(back.right, lessThanOrEqualTo(title.left));
    expect(
      find.byKey(const Key('page.back.pinned')).hitTestable(),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('page.back')));
    await everyFrame();
    expect(find.byKey(const Key('settings.range')), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('a page inside Settings keeps its place across tabs', (
    tester,
  ) async {
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(settings: onboarded),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.range');
    const preset = Key('range.preset.standard');
    expect(find.byKey(preset), findsOneWidget);
    await tester.tapKey('tab.home');
    expect(find.byKey(preset), findsNothing);
    await tester.tapKey('tab.settings');
    expect(find.byKey(preset), findsOneWidget);
    await tester.tapKey('page.back');
    expect(find.byKey(const Key('settings.range')), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('setup shows failure, retries, then connects', (tester) async {
    final source = ScriptedSource(signInFlow);
    final withScripted = fakeDependencies(
      settings: onboarded,
      extraSources: [
        SourceOption(source: source, name: 'LibreLinkUp', description: 'x'),
      ],
    );
    await tester.pumpSteadyApp(dependencies: withScripted);
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    await tester.tapKey('source.scripted');
    expect(find.text('Sign in to LibreLinkUp'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('setup.field.email')), 'a@b.c');
    final password = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('setup.field.password')),
        matching: find.byType(EditableText),
      ),
    );
    expect(password.obscureText, isTrue);
    final email = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('setup.field.email')),
        matching: find.byType(EditableText),
      ),
    );
    expect(email.obscureText, isFalse);
    // Sign In waits for both fields.
    expect(
      tester
          .widget<PrimaryButton>(find.byKey(const Key('setup.action')))
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.byKey(const Key('setup.field.password')),
      'secret',
    );
    await tester.pump();
    expect(
      tester
          .widget<PrimaryButton>(find.byKey(const Key('setup.action')))
          .onPressed,
      isNotNull,
    );
    await tester.tapKey('setup.action');
    expect(find.text('Could not sign in'), findsOneWidget);
    expect(
      find.text('The email or password was not accepted.'),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsOneWidget);
    await tester.tapKey('setup.action');
    expect(find.text('Check the email and password.'), findsOneWidget);
    await tester.tapKey('setup.action');
    expect(find.text('Connected'), findsWidgets);
    expect(
      (await withScripted.settings.read()).activeSource,
      const SourceId('scripted'),
    );
    await tester.tapKey('setup.action');
    expect(find.text('Glucose source'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('cancel leaves setup without connecting', (tester) async {
    final deps = fakeDependencies(
      settings: onboarded.copyWith(activeSource: () => null),
    );
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.source');
    expect(find.text('Connect Sample data'), findsOneWidget);
    await tester.tapKey('source.demo');
    await tester.tapKey('setup.cancel');
    expect(find.text('Glucose source'), findsOneWidget);
    expect((await deps.settings.read()).activeSource, isNull);
    await tester.tapKey('page.back');
    expect(find.text('Not connected'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('target range presets, steps and reset', (tester) async {
    final deps = fakeDependencies(settings: onboarded);
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('tab.settings');
    expect(find.text('Standard'), findsOneWidget);
    await tester.tapKey('settings.range');
    expect(find.byKey(const Key('range.goals')), findsOneWidget);
    expect(find.text('over 70%'), findsOneWidget);
    expect(find.byKey(const Key('range.reset')), findsNothing);

    await tester.tapKey('range.preset.tight');
    expect((await deps.settings.read()).targetRange.high, 140);
    expect(find.byKey(const Key('range.goals')), findsNothing);
    expect(find.textContaining('Shah et al.'), findsOneWidget);

    await tester.tapKey('range.preset.olderOrHighRisk');
    expect(find.text('over 50%'), findsOneWidget);
    expect(find.text('under 10%'), findsOneWidget);

    Future<void> tapLabel(String label) async {
      final f = find.bySemanticsLabel(label);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    expect(find.byKey(const Key('range.limits')), findsNothing);
    await tester.tapKey('range.preset.custom');
    expect(find.text('180 mg/dL'), findsOneWidget);
    await tapLabel('Raise High');
    expect(find.text('190 mg/dL'), findsOneWidget);
    await tapLabel('Lower Very low');
    final edited = await deps.settings.read();
    expect(edited.rangePreset, RangePreset.custom);
    expect(edited.targetRange.veryLow, 50);
    expect(edited.targetRange.high, 190);

    await tester.tapKey('range.reset');
    final reset = await deps.settings.read();
    expect(reset.targetRange, TargetRange.standard);
    expect(reset.rangePreset, RangePreset.standard);
    // Scrolled down to Reset, the title row is gone: the back button
    // stays pinned in the corner.
    await tester.tapKey('page.back.pinned');
    expect(find.text('70–180 mg/dL'), findsOneWidget);
    await tester.unmountApp();
  });

  testWidgets('diagnostics copies its report', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await useTallSurface(tester);
    final deps = fakeDependencies(
      settings: onboarded,
      flags: FeatureFlags(profile: BuildProfile.test),
    );
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.diagnostics');
    await tester.tapKey('diagnostics.copy');
    expect(copied, contains('Steady diagnostics'));
    expect(copied, contains('Active source: Sample data'));
    expect(copied, contains('[sync] demo: fetched '));
    await tester.tapKey('diagnostics.refresh');
    await tester.unmountApp();
  });

  testWidgets('settings links to the privacy policy and support pages', (
    tester,
  ) async {
    final opened = <Uri>[];
    await useTallSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: onboarded,
        openUrl: (u) async {
          opened.add(u);
          return true;
        },
      ),
    );
    await tester.tapKey('tab.settings');
    await tester.tapKey('settings.privacy');
    await tester.tapKey('settings.support');
    expect(opened, [SteadyLinks.privacy, SteadyLinks.support]);
    await tester.unmountApp();
  });

  testWidgets('demo mode logs meals and sleep and can open at a given screen', (
    tester,
  ) async {
    final now = DateTime(2026, 11, 30, 18, 40);
    final deps = AppDependencies.demo(
      clock: () => now,
      startRoutes: [Routes.settings, Routes.targetRange],
    );
    final meals = await deps.logs.range(
      now.subtract(const Duration(days: 14)),
      now,
    );
    expect(meals.whereType<MealEntry>().length, greaterThan(30));
    final sleep = await deps.activity.range(
      now.subtract(const Duration(days: 14)),
      now,
      kind: ActivitySampleKind.sleep,
    );
    expect(sleepSessions(sleep).length, greaterThanOrEqualTo(13));
    await tester.pumpSteadyApp(dependencies: deps);
    await tester.pumpAndSettle();
    expect(find.byType(TargetRangeScreen), findsOneWidget);
    await tester.unmountApp();
  });

  test('the demo clock starts at the given time and runs on', () {
    var real = DateTime(2026, 12, 1, 7);
    final clock = demoClock('2026-11-30T18:40', system: () => real);
    expect(clock(), DateTime(2026, 11, 30, 18, 40));
    real = real.add(const Duration(minutes: 5));
    expect(clock(), DateTime(2026, 11, 30, 18, 45));
    expect(demoClock(null, system: () => real)(), real);
    expect(demoClock('not a time', system: () => real)(), real);
  });

  testWidgets('first run works on SQLite storage', (tester) async {
    final storage = (await tester.runAsync(SteadyStorage.inMemory))!;
    final base = fakeDependencies();
    final deps = AppDependencies(
      clock: base.clock,
      catalog: base.catalog,
      settings: storage.settings,
      readings: storage.glucose,
      logs: storage.logs,
      activity: storage.activity,
      syncState: storage.syncState,
      reads: storage.reads,
      syncEvery: null,
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(SteadyApp(dependencies: deps));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.tapKey('onboarding.start');
    await tester.tapKey('onboarding.tour.continue');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('onboarding.accept')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Glucose units'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('onboarding.units.continue')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.tapKey('source.demo');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('setup.action')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tabs')), findsOneWidget);
    await tester.runAsync(() async {
      final raw = await storage.glucose.raw(
        e2eNow.subtract(const Duration(days: 1)),
        e2eNow,
      );
      expect(raw, isNotEmpty);
      expect((await storage.settings.read()).onboardingComplete, isTrue);
      await tester.pumpWidget(const SizedBox());
      await deps.dispose();
      await storage.close();
    });
  });
}
