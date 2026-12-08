@Tags(['golden'])
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';

import '../../integration_test/flows/flow_helpers.dart';
import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/scripted_source.dart';

/// One golden per shell screen state, in dark (the default); key screens
/// also in light and at 1.6x text.
void main() {
  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(CupertinoApp),
      matchesGoldenFile('shell/$name.png'),
    );
  }

  Future<void> open(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
    Brightness brightness = Brightness.dark,
    double textScale = 1,
    List<SourceOption> extra = const [],
    LicenseLoader? licenses,
    FeatureFlags? flags,
  }) async {
    await usePhoneSurface(tester);
    await tester.pumpSteadyApp(
      dependencies: fakeDependencies(
        settings: settings,
        extraSources: extra,
        licenses: licenses,
        flags: flags,
      ),
      brightness: brightness,
      textScale: textScale,
    );
  }

  group('onboarding', () {
    for (final (name, b, scale) in [
      ('welcome', Brightness.dark, 1.0),
      ('welcome_light', Brightness.light, 1.0),
      ('welcome_large', Brightness.dark, 1.6),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, brightness: b, textScale: scale);
        await shot(tester, name);
        await tester.unmountApp();
      });
    }

    for (final (name, b, scale) in [
      ('tour', Brightness.dark, 1.0),
      ('tour_light', Brightness.light, 1.0),
      ('tour_large', Brightness.dark, 1.6),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, brightness: b, textScale: scale);
        await tester.tapKey('onboarding.start');
        await shot(tester, name);
        await tester.unmountApp();
      });
    }

    for (final (name, b, scale) in [
      ('disclaimer_dark', Brightness.dark, 1.0),
      ('disclaimer_light', Brightness.light, 1.0),
      ('disclaimer_large', Brightness.dark, 1.6),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, brightness: b, textScale: scale);
        await tester.tapKey('onboarding.start');
        await tester.tapKey('onboarding.tour.continue');
        await shot(tester, name);
        await tester.unmountApp();
      });
    }

    testWidgets('units', (tester) async {
      await open(tester, settings: const AppSettings(disclaimerAccepted: true));
      await shot(tester, 'units');
      await tester.tapText('mmol/L');
      await shot(tester, 'units_mmol');
      await tester.unmountApp();
    });

    testWidgets('source', (tester) async {
      await open(tester, settings: const AppSettings(disclaimerAccepted: true));
      await tester.tapKey('onboarding.units.continue');
      await shot(tester, 'source');
      await tester.unmountApp();
    });
  });

  group('setup', () {
    testWidgets('info', (tester) async {
      await open(tester, settings: const AppSettings(disclaimerAccepted: true));
      await tester.tapKey('onboarding.units.continue');
      await tester.tapKey('source.demo');
      await shot(tester, 'setup_info');
      await tester.unmountApp();
    });

    testWidgets('credentials, failed, retry, done', (tester) async {
      await open(
        tester,
        settings: const AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
        ),
        extra: [
          SourceOption(
            source: ScriptedSource(signInFlow),
            name: 'LibreLinkUp',
            description: 'Readings shared from the sensor app.',
          ),
        ],
      );
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.source');
      await shot(tester, 'sources');
      await tester.tapKey('source.scripted');
      await shot(tester, 'setup_credentials');
      await tester.tapKey('setup.action');
      await shot(tester, 'setup_failed');
      await tester.tapKey('setup.action');
      await shot(tester, 'setup_credentials_error');
      await tester.tapKey('setup.action');
      await shot(tester, 'setup_done');
      await tester.unmountApp();
    });
  });

  group('app', () {
    for (final (name, b, scale) in [
      ('settings_dark', Brightness.dark, 1.0),
      ('settings_light', Brightness.light, 1.0),
      ('settings_large', Brightness.dark, 1.6),
    ]) {
      testWidgets(name, (tester) async {
        await open(
          tester,
          settings: onboarded,
          brightness: b,
          textScale: scale,
        );
        await tester.tapKey('tab.settings');
        await shot(tester, name);
        await tester.unmountApp();
      });
    }

    testWidgets('settings with workout import on', (tester) async {
      await usePhoneSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(
          settings: onboarded,
          workouts: FakeWorkoutSource(),
          workoutImport: InMemoryWorkoutImportStore(
            WorkoutImportState(enabled: true),
          ),
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_workouts');
      await tester.unmountApp();
    });

    testWidgets('test build: feature flags', (tester) async {
      await useTallSurface(tester);
      final store = KeyValueFeatureFlagStore(InMemorySecretStore());
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(
          settings: onboarded,
          flags: FeatureFlags(profile: BuildProfile.test),
          flagStore: store,
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_test_build');
      await tester.tapKey('settings.flags');
      await shot(tester, 'feature_flags');
      await tester.tapKey('flags.librelinkup');
      await shot(tester, 'feature_flags_changed');
      await tester.unmountApp();
    });

    testWidgets('settings: Rate Steady on iPhone', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await usePhoneSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(settings: onboarded),
      );
      await tester.tapKey('tab.settings');
      final rate = find.byKey(const Key('settings.rate'));
      await reveal(tester, rate);
      await tester.ensureVisible(rate);
      await tester.pumpAndSettle();
      await shot(tester, 'settings_rate');
      await tester.unmountApp();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('settings: live reading on the Lock Screen', (tester) async {
      await usePhoneSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(
          settings: onboarded.copyWith(liveActivity: true),
          liveActivity: RecordingLiveActivityHost(),
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_live_activity');
      await tester.unmountApp();
    });

    testWidgets('settings: saving glucose to Apple Health', (tester) async {
      await useTallSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(
          settings: onboarded.copyWith(activeSource: () => SourceId.libre3Ble),
          extraSources: [
            SourceOption(
              source: FakeGlucoseSource(id: SourceId.libre3Ble),
              name: 'Sensor',
              description: 'Direct connection, as a test stand-in.',
            ),
          ],
          steps: FakeStepsSource(),
          exportTarget: FakeGlucoseExportTarget(),
          glucoseExport: InMemoryWorkoutImportStore(
            WorkoutImportState(enabled: true),
          ),
          healthAccessUrl: Uri.parse('app-settings:'),
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_save_to_health');
      await tester.unmountApp();
    });

    testWidgets('settings: data sources with steps, sleep and health '
        'access', (tester) async {
      await useTallSurface(tester);
      await tester.pumpSteadyApp(
        dependencies: fakeDependencies(
          settings: onboarded,
          workouts: FakeWorkoutSource(),
          sleep: FakeSleepSource(),
          steps: FakeStepsSource(),
          healthAccessUrl: Uri.parse('app-settings:'),
          workoutImport: InMemoryWorkoutImportStore(
            WorkoutImportState(enabled: true),
          ),
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_data_sources');
      await tester.unmountApp();
    });

    testWidgets('settings with no source', (tester) async {
      await open(
        tester,
        settings: const AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
          unit: GlucoseUnit.mmol,
        ),
      );
      await tester.tapKey('tab.settings');
      await shot(tester, 'settings_no_source_mmol');
      await tester.unmountApp();
    });

    testWidgets('target range', (tester) async {
      await open(tester, settings: onboarded);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.range');
      await shot(tester, 'target_range');
      // Scrolled past the title: the back button stays in the corner.
      await tester.drag(
        find.byKey(const Key('page.scroll')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      await shot(tester, 'target_range_scrolled');
      await tester.unmountApp();
    });

    testWidgets('target range, tight', (tester) async {
      await open(
        tester,
        settings: AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
          activeSource: SourceId.demo,
          rangePreset: RangePreset.tight,
          targetRange: RangePreset.tight.range!,
        ),
      );
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.range');
      await shot(tester, 'target_range_tight');
      await tester.unmountApp();
    });

    testWidgets('where the ranges come from', (tester) async {
      await open(tester, settings: onboarded);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.range');
      await tester.tapKey('range.info');
      await shot(tester, 'range_about');
      await tester.unmountApp();
    });

    testWidgets('target range, custom in mmol/L', (tester) async {
      await open(
        tester,
        settings: const AppSettings(
          disclaimerAccepted: true,
          onboardingComplete: true,
          activeSource: SourceId.demo,
          unit: GlucoseUnit.mmol,
          rangePreset: RangePreset.custom,
          targetRange: TargetRange(
            veryLow: 60,
            low: 80,
            high: 160,
            veryHigh: 220,
          ),
        ),
      );
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.range');
      await shot(tester, 'target_range_custom_mmol');
      await tester.unmountApp();
    });

    testWidgets('diagnostics', (tester) async {
      await open(
        tester,
        settings: onboarded,
        flags: FeatureFlags(profile: BuildProfile.test),
      );
      await tester.tapKey('tab.settings');
      await reveal(tester, find.byKey(const Key('settings.diagnostics')));
      await tester.tapKey('settings.diagnostics');
      await shot(tester, 'diagnostics');
      await tester.unmountApp();
    });

    testWidgets('open source', (tester) async {
      await open(tester, settings: onboarded);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.opensource');
      await shot(tester, 'open_source');
      await tester.unmountApp();
    });

    testWidgets('open source, light', (tester) async {
      await open(tester, settings: onboarded, brightness: Brightness.light);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.opensource');
      await shot(tester, 'open_source_light');
      await tester.unmountApp();
    });

    testWidgets('open source, one component', (tester) async {
      await open(tester, settings: onboarded);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.opensource');
      await tester.tapKey('opensource.package.bloc');
      await shot(tester, 'open_source_package');
      await tester.unmountApp();
    });

    testWidgets('open source, engine libraries', (tester) async {
      await open(tester, settings: onboarded);
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.opensource');
      await tester.tapKey('opensource.engine');
      await shot(tester, 'open_source_engine');
      await tester.tapKey('opensource.package.skia');
      await shot(tester, 'open_source_library');
      await tester.unmountApp();
    });

    testWidgets('open source, failed', (tester) async {
      await open(
        tester,
        settings: onboarded,
        licenses: () async => throw StateError('no'),
      );
      await tester.tapKey('tab.settings');
      await tester.tapKey('settings.opensource');
      await shot(tester, 'open_source_failed');
      await tester.unmountApp();
    });
  });
}
