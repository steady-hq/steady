import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

const _src = SourceId('fake');
final _now = DateTime(2026, 12, 3, 9, 41);

GlucoseReading _r(DateTime t, double mgdl) =>
    GlucoseReading(time: t, mgdl: mgdl, source: _src);

class _Log implements DiagnosticsSink {
  final lines = <String>[];
  @override
  void add(String tag, String message) => lines.add('$tag: $message');
}

void main() {
  late FakeClock clock;
  late InMemorySettingsStore settings;
  late InMemoryGlucoseRepository readings;
  late RecordingGlancePublisher widgets;
  late GlanceFeed feed;
  late RecordingLiveActivityHost host;
  late _Log log;
  late LiveActivityKeeper keeper;

  void setUpWith({bool on = false}) {
    clock = FakeClock(_now);
    settings = InMemorySettingsStore(AppSettings(liveActivity: on));
    readings = InMemoryGlucoseRepository(
      readings: [_r(_now.subtract(const Duration(minutes: 2)), 121)],
    );
    widgets = RecordingGlancePublisher();
    feed = GlanceFeed(
      readings: readings,
      settings: settings,
      publisher: widgets,
      clock: clock.call,
    );
    host = RecordingLiveActivityHost();
    log = _Log();
    keeper = LiveActivityKeeper(
      settings: settings,
      host: host,
      feed: feed,
      log: log,
    );
  }

  Future<void> settle() async {
    // Let the settings stream deliver, then wait for the queued work.
    await Future<void>.delayed(Duration.zero);
    await keeper.idle;
  }

  Future<void> turn(bool on) async {
    final s = await settings.read();
    await settings.write(s.copyWith(liveActivity: on));
    await settle();
  }

  group('LiveActivityKeeper', () {
    test('does nothing while the switch is off', () async {
      setUpWith();
      keeper.start();
      await settle();
      await keeper.resumed();

      expect(host.calls, isEmpty);
      expect(keeper.enabled, isFalse);
    });

    test('shows the latest reading when the switch is turned on', () async {
      setUpWith();
      keeper.start();
      await settle();

      await turn(true);

      expect(host.calls, ['show 121']);
      expect(
        host.showing!.readingTime,
        _now.subtract(const Duration(minutes: 2)).toUtc(),
      );
      // The widgets got the same snapshot.
      expect(widgets.published.last, same(host.showing));
    });

    test('shows it at start when the switch is already on', () async {
      setUpWith(on: true);
      keeper.start();
      await settle();

      expect(host.calls, ['show 121']);
    });

    test('ends it when the switch is turned off', () async {
      setUpWith(on: true);
      keeper.start();
      await settle();

      await turn(false);

      expect(host.calls, ['show 121', 'end']);
      expect(host.showing, isNull);
    });

    test(
      'a settings change that leaves the switch alone does nothing',
      () async {
        setUpWith(on: true);
        keeper.start();
        await settle();

        final s = await settings.read();
        await settings.write(s.copyWith(unit: GlucoseUnit.mmol));
        await settle();

        expect(host.calls, ['show 121']);
      },
    );

    test('shows it again each time the app comes to the front', () async {
      setUpWith(on: true);
      keeper.start();
      await settle();

      // Hours later, with a newer reading stored meanwhile.
      clock.advance(const Duration(hours: 9));
      await readings.upsert([_r(clock(), 140)]);
      await keeper.resumed();

      expect(host.calls, ['show 121', 'show 140']);
    });

    test('does not start it where the system has it turned off', () async {
      setUpWith(on: true);
      host.supported = LiveActivitySupport.turnedOffInSystem;
      keeper.start();
      await settle();
      await keeper.resumed();

      expect(host.calls, isEmpty);
    });

    test('logs a view the system refused to start', () async {
      setUpWith(on: true);
      host.showError = StateError('not in front');
      keeper.start();
      await settle();

      expect(log.lines.single, contains('live view: could not show'));
    });

    test('logs what the view did, for the diagnostics screen', () async {
      setUpWith(on: true);
      keeper.start();
      await settle();
      await keeper.resumed();
      await turn(false);

      expect(log.lines, [
        'live view: started, reading 121',
        'live view: updated, reading 121',
        'live view: ended',
      ]);
    });

    test('logs when the system has it turned off', () async {
      setUpWith(on: true);
      host.supported = LiveActivitySupport.turnedOffInSystem;
      keeper.start();
      await settle();

      expect(log.lines, ['live view: turned off in the system settings']);
    });

    test('shows the empty view when there is no reading yet', () async {
      setUpWith(on: true);
      readings = InMemoryGlucoseRepository();
      feed = GlanceFeed(
        readings: readings,
        settings: settings,
        publisher: widgets,
        clock: clock.call,
      );
      keeper = LiveActivityKeeper(settings: settings, host: host, feed: feed);
      keeper.start();
      await settle();

      expect(host.calls, ['show ${GlanceComposer.noValue}']);
      expect(host.showing!.readingTime, isNull);
    });
  });

  group('LiveActivityCubit', () {
    test('stays hidden where the phone has no live view', () async {
      setUpWith();
      host.supported = LiveActivitySupport.unsupported;
      final cubit = LiveActivityCubit(settings: settings, host: host);
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.available, isFalse);
      expect(cubit.state.loaded, isFalse);
      await cubit.close();
    });

    test('follows the setting and writes the switch', () async {
      setUpWith();
      final cubit = LiveActivityCubit(settings: settings, host: host);
      await Future<void>.delayed(Duration.zero);
      expect(
        cubit.state,
        const LiveActivityView(
          support: LiveActivitySupport.available,
          loaded: true,
        ),
      );
      expect(
        cubit.state.subtitle(LiveActivityCopy.ios),
        LiveActivityCopy.ios.subtitle,
      );

      await cubit.setEnabled(true);
      await Future<void>.delayed(Duration.zero);

      expect((await settings.read()).liveActivity, isTrue);
      expect(cubit.state.enabled, isTrue);
      await cubit.close();
    });

    test('says when the system has it turned off', () async {
      setUpWith();
      host.supported = LiveActivitySupport.turnedOffInSystem;
      final cubit = LiveActivityCubit(settings: settings, host: host);
      await Future<void>.delayed(Duration.zero);

      expect(cubit.state.available, isTrue);
      expect(
        cubit.state.subtitle(LiveActivityCopy.ios),
        LiveActivityCopy.ios.turnedOff,
      );

      // Turned on in the system meanwhile.
      host.supported = LiveActivitySupport.available;
      await cubit.recheck();
      expect(
        cubit.state.subtitle(LiveActivityCopy.ios),
        LiveActivityCopy.ios.subtitle,
      );
      await cubit.close();
    });

    test('Android words it as a quiet notification', () {
      const off = LiveActivityView(
        support: LiveActivitySupport.turnedOffInSystem,
        loaded: true,
      );
      const on = LiveActivityView(
        support: LiveActivitySupport.available,
        loaded: true,
        enabled: true,
      );
      expect(
        off.subtitle(LiveActivityCopy.android),
        'Notifications are off for Steady',
      );
      expect(on.subtitle(LiveActivityCopy.android), contains('never a sound'));
      expect(LiveActivityCopy.android.footer, isNot(contains('iOS')));
      expect(
        LiveActivityCopy.android.footer,
        isNot(contains('Dynamic Island')),
      );
    });
  });
}
