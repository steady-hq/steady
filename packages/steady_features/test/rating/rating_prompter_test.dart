import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _start = DateTime(2026, 12, 1, 9);

GlucoseReading _r(DateTime t, double mgdl, {SourceId source = _src}) =>
    GlucoseReading(time: t, mgdl: mgdl, source: source);

void main() {
  late FakeClock clock;
  late InMemorySettingsStore settings;
  late InMemoryGlucoseRepository readings;
  late InMemoryRatingStore store;
  late FakeReviewAsker asker;
  late RatingPrompter prompter;

  RatingPrompter build({AppSettings? s}) => RatingPrompter(
    moments: RatingMoments(store: store, now: clock.call, version: '26.12.2'),
    readings: readings,
    settings: settings,
    clock: clock.call,
    asker: asker,
    afterShare: Duration.zero,
  );

  setUp(() {
    clock = FakeClock(_start);
    settings = InMemorySettingsStore(
      const AppSettings(activeSource: _src, onboardingComplete: true),
    );
    readings = InMemoryGlucoseRepository();
    store = InMemoryRatingStore();
    asker = FakeReviewAsker();
    prompter = build();
  });

  tearDown(() => prompter.dispose());

  /// A new install on day 0, then a reading each day for [days] days,
  /// with the app never opened: widgets, the Watch or the Live Activity.
  Future<void> wearFor(int days) async {
    await prompter.start();
    for (var d = 0; d < days; d++) {
      clock.set(_start.add(Duration(days: d)));
      await readings.upsert([_r(clock(), 110)]);
      await prompter.look();
    }
  }

  /// Opens the app now with a fresh reading of [mgdl], and waits past the
  /// settle time.
  Future<void> openNow({double mgdl = 110}) async {
    await readings.upsert([_r(clock(), mgdl)]);
    await prompter.opened();
    clock.advance(const Duration(seconds: 30));
  }

  Future<int> activeDays() async =>
      (await prompter.moments.standing()).activeDays;

  test('a day counts when readings from the own source were stored', () async {
    await prompter.start();
    expect(await activeDays(), 0);
    await readings.upsert([
      _r(clock().subtract(const Duration(minutes: 5)), 110),
      _r(clock(), 110, source: SourceId.demo),
    ]);
    await prompter.look();
    expect(await activeDays(), 1);
  });

  test('without opening the app, two weeks of readings qualify', () async {
    await wearFor(15);
    expect(await activeDays(), 14);
    expect((await prompter.moments.standing()).qualified, isTrue);
  });

  test('demo data never counts', () async {
    await settings.write(
      const AppSettings(activeSource: SourceId.demo, onboardingComplete: true),
    );
    await wearFor(15);
    expect(await activeDays(), 0);
  });

  test('a new install does not count history imported at setup', () async {
    await settings.write(const AppSettings());
    prompter = build();
    await prompter.start();
    await settings.write(
      const AppSettings(activeSource: _src, onboardingComplete: true),
    );
    await readings.upsert([
      for (var d = 1; d <= 20; d++)
        _r(clock().subtract(Duration(days: d)), 110),
    ]);
    await prompter.look();
    expect(await activeDays(), 0);
  });

  test('an update keeps counting for people already set up', () async {
    // Twenty days of readings before the version with these rules.
    await readings.upsert([
      for (var d = 0; d < 20; d++) _r(clock().subtract(Duration(days: d)), 110),
    ]);
    await prompter.start();
    final standing = await prompter.moments.standing();
    expect(standing.activeDays, 14);
    expect(standing.oldEnough, isTrue);
    await openNow();
    expect(await prompter.reportShared(), isTrue);
  });

  test('a regular is asked once after sharing a report', () async {
    await wearFor(15);
    await openNow();
    expect(await prompter.reportShared(), isTrue);
    expect(asker.asks, 1);

    clock.advance(const Duration(minutes: 5));
    expect(await prompter.reportShared(), isFalse);
    await prompter.tabShown('insights');
    clock.advance(const Duration(minutes: 1));
    expect(await prompter.tabShown('home'), isFalse);
    expect(asker.asks, 1);
  });

  test('a regular is asked on leaving Insights after a real look', () async {
    await wearFor(15);
    await openNow();
    await prompter.tabShown('home');
    await prompter.tabShown('insights');
    clock.advance(const Duration(seconds: 3));
    expect(await prompter.tabShown('home'), isFalse);
    await prompter.tabShown('insights');
    clock.advance(const Duration(seconds: 8));
    expect(await prompter.tabShown('settings'), isTrue);
    expect(asker.asks, 1);
  });

  test('closing the app on Insights asks at the next tab change', () async {
    await wearFor(15);
    await openNow();
    await prompter.tabShown('insights');
    clock.advance(const Duration(seconds: 20));
    prompter.closed();

    clock.advance(const Duration(hours: 2));
    await openNow();
    // Back on Insights for a moment only: still the owed moment.
    expect(await prompter.tabShown('home'), isTrue);
    expect(asker.asks, 1);
  });

  test('closing after a quick look owes nothing', () async {
    await wearFor(15);
    await openNow();
    await prompter.tabShown('insights');
    clock.advance(const Duration(seconds: 2));
    prompter.closed();
    await prompter.opened();
    await prompter.tabShown('home');
    clock.advance(const Duration(seconds: 30));
    expect(await prompter.tabShown('settings'), isFalse);
    expect(asker.asks, 0);
  });

  test('nobody is asked in the first two weeks', () async {
    await wearFor(10);
    await openNow();
    expect(await prompter.reportShared(), isFalse);
    expect(asker.asks, 0);
  });

  test('an out-of-range reading seen in the app holds asks back', () async {
    await wearFor(15);
    await openNow(mgdl: 240);
    clock.advance(const Duration(hours: 1));
    await openNow();
    expect(await prompter.reportShared(), isFalse);

    clock.advance(const Duration(hours: 24));
    await openNow();
    expect(await prompter.reportShared(), isTrue);
  });

  test('the moment must be calm: a fresh reading', () async {
    await wearFor(15);
    await openNow();
    clock.advance(const Duration(hours: 2));
    await prompter.opened();
    clock.advance(const Duration(seconds: 30));
    expect(await prompter.reportShared(), isFalse);
    expect(asker.asks, 0);
  });

  test('never right after opening, nor in the background', () async {
    await wearFor(15);
    await readings.upsert([_r(clock(), 110)]);
    await prompter.opened();
    expect(await prompter.reportShared(), isFalse);
    clock.advance(const Duration(seconds: 30));
    prompter.closed();
    expect(await prompter.reportShared(), isFalse);
    expect(asker.asks, 0);
  });

  test('the status cubit shows progress and the test switch', () async {
    await wearFor(3);
    final cubit = RatingStatusCubit(prompter);
    await cubit.load();
    expect(cubit.state!.standing.activeDays, 3);
    expect(cubit.state!.last, isNull);
    expect(
      RatingCopy.status(cubit.state!.standing),
      '3 of 8 days, under 2 weeks',
    );
    await cubit.setForced(true);
    expect(cubit.state!.standing.qualified, isTrue);
    expect(RatingCopy.status(cubit.state!.standing), 'Regular (switch on)');
    await cubit.close();
  });

  test('with the switch on, a share asks even after a high reading', () async {
    // A tester a few days in, glucose above range now and earlier today:
    // before, the switch only skipped the two weeks, so nothing showed.
    await wearFor(3);
    await prompter.moments.setForceQualified(true);
    await openNow(mgdl: 240);
    await prompter.look();
    expect(await prompter.reportShared(), isTrue);
    expect(asker.asks, 1);
    expect(RatingCopy.moment(prompter.lastMoment!), 'Report shared: asked');
    // And again at the next moment: the switch lifts the once-per-version
    // limit so each moment can be tried.
    expect(await prompter.tabShown('insights'), isFalse);
    clock.advance(const Duration(seconds: 6));
    expect(await prompter.tabShown('home'), isTrue);
    expect(asker.asks, 2);
  });

  test('the last moment says why it did not ask', () async {
    await wearFor(15);
    final cubit = RatingStatusCubit(prompter);
    await openNow(mgdl: 240);
    await prompter.look();
    expect(await prompter.reportShared(), isFalse);
    await Future<void>.delayed(Duration.zero);
    await cubit.load();
    expect(
      RatingCopy.moment(cubit.state!.last!),
      'Report shared: latest reading not in range or over 1 h old',
    );
    // Back in range, the high reading still holds it back for 3 hours.
    await openNow();
    expect(await prompter.reportShared(), isFalse);
    expect(prompter.lastMoment!.block, RatingBlock.recentTrouble);
    clock.advance(const Duration(hours: 4));
    await openNow();
    expect(await prompter.reportShared(), isTrue);
    await cubit.close();
  });
}
