import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:source_health/source_health.dart';
import 'package:source_health/testing.dart';
import 'package:steady_core/contracts.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 17, 42, 10);
  final dayAgo = now.subtract(const Duration(days: 1));

  FakeHealthGateway gatewayWithDay(HealthPlatform platform) =>
      FakeHealthGateway(platform: platform)
        ..addSeries(start: dayAgo, count: 288, valueAt: (i) => 90.0 + i % 60);

  Future<HealthGlucoseSource> connected(
    FakeHealthGateway gateway, {
    FakeClock? clock,
  }) async {
    final source = HealthGlucoseSource(
      gateway: gateway,
      clock: (clock ?? FakeClock(now)).call,
      store: InMemorySecretStore({HealthGlucoseSource.connectedKey: 'true'}),
    );
    await source.restore();
    return source;
  }

  for (final platform in HealthPlatform.values) {
    glucoseSourceContract(
      name: 'health (${platform.label})',
      create: () => connected(gatewayWithDay(platform)),
      window: TimeRange(dayAgo, now),
      dispose: (s) => (s as HealthGlucoseSource).dispose(),
    );
  }

  test('oldestTime is the oldest sample, or null when there is none or '
      'access is off', () async {
    final gateway = FakeHealthGateway(platform: HealthPlatform.healthConnect);
    final source = await connected(gateway);
    expect(await source.oldestTime(), isNull);
    final old = now.subtract(const Duration(days: 700));
    gateway
      ..addSeries(start: dayAgo, count: 12)
      ..addSeries(start: old, count: 12);
    expect(await source.oldestTime(), old);
    gateway.readDenied = true;
    expect(await source.oldestTime(), isNull);
  });

  group('restore', () {
    test('needs setup when setup never finished', () async {
      final source = HealthGlucoseSource(
        gateway: gatewayWithDay(HealthPlatform.appleHealth),
        clock: FakeClock(now).call,
        store: InMemorySecretStore(),
      );
      await source.restore();
      expect((await source.status.first).state, SourceState.needsSetup);
      await expectLater(
        source.fetch(dayAgo, now),
        throwsA(isA<SourceException>()),
      );
    });

    test('connected after a restart on iOS, where access is unknown', () async {
      final gateway = gatewayWithDay(HealthPlatform.appleHealth);
      final source = await connected(gateway);
      expect(gateway.access, isNull);
      expect((await source.status.first).state, SourceState.connected);
      expect(gateway.accessRequests, 0, reason: 'no sheet on restore');
    });

    test('permission error when Health Connect says access is off', () async {
      final gateway = gatewayWithDay(HealthPlatform.healthConnect)
        ..access = false;
      final source = await connected(gateway);
      final status = await source.status.first;
      expect(status.state, SourceState.error);
      expect(status.error, SourceErrorKind.permissionDenied);
    });

    test('unavailable when Health Connect was removed', () async {
      final gateway = gatewayWithDay(HealthPlatform.healthConnect)
        ..availabilityValue = HealthAvailability.notInstalled;
      final source = await connected(gateway);
      expect((await source.status.first).error, SourceErrorKind.unavailable);
    });
  });

  group('setup flow', () {
    late FakeHealthGateway gateway;
    late InMemorySecretStore store;
    late HealthGlucoseSource source;

    setUp(() async {
      gateway = gatewayWithDay(HealthPlatform.appleHealth);
      store = InMemorySecretStore();
      source = HealthGlucoseSource(
        gateway: gateway,
        clock: FakeClock(now).call,
        store: store,
      );
      await source.restore();
    });

    test('asks, connects, remembers, and counts the last day', () async {
      final flow = source.createSetupFlow();
      expect(flow.current, isA<SetupPermission>());
      expect(flow.current.title, 'Read glucose from Apple Health');
      final seen = <SetupStep>[];
      final sub = flow.steps.listen(seen.add);
      await flow.submit(const SetupContinue());
      await sub.cancel();

      expect(seen.whereType<SetupSearching>(), isNotEmpty);
      final done = flow.current as SetupDone;
      expect(done.title, 'Connected to Apple Health');
      expect(done.body, contains('288 glucose readings'));
      expect(gateway.accessRequests, 1);
      expect(store.values[HealthGlucoseSource.connectedKey], 'true');
      expect((await source.status.first).state, SourceState.connected);
    });

    test('says where to look when the last day is empty', () async {
      gateway.glucose.clear();
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      final done = flow.current as SetupDone;
      expect(done.body, contains('No glucose readings'));
      expect(done.body, contains('Settings > Health'));
    });

    test('a declined sheet fails, and retry can succeed', () async {
      gateway.grant = false;
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      final failed = flow.current as SetupFailed;
      expect(failed.kind, SourceErrorKind.permissionDenied);
      expect(failed.canRetry, isTrue);
      expect((await source.status.first).state, SourceState.needsSetup);
      expect(store.values, isEmpty);

      gateway.grant = true;
      await flow.submit(const SetupRetry());
      expect(flow.current, isA<SetupDone>());
    });

    test('Health Connect read denied after the sheet fails', () async {
      gateway
        ..platform = HealthPlatform.healthConnect
        ..readDenied = true;
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      expect(
        (flow.current as SetupFailed).body,
        contains('Health Connect > App permissions'),
      );
    });

    test('Health Connect missing fails with a retry', () async {
      gateway
        ..platform = HealthPlatform.healthConnect
        ..availabilityValue = HealthAvailability.notInstalled;
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      final failed = flow.current as SetupFailed;
      expect(failed.title, 'Health Connect is not installed');
      expect(failed.kind, SourceErrorKind.unavailable);
      expect(failed.canRetry, isTrue);
      expect(gateway.accessRequests, 0);
    });

    test('a gateway error becomes a failed step', () async {
      gateway.failure = const SourceException(SourceErrorKind.unknown, 'boom');
      gateway.grant = true;
      final flow = source.createSetupFlow();
      await flow.submit(const SetupContinue());
      expect((flow.current as SetupFailed).body, 'boom');
    });
  });

  group('fetch', () {
    test('goes stale when nothing recent arrives, and recovers', () async {
      final clock = FakeClock(now);
      final gateway = gatewayWithDay(HealthPlatform.appleHealth);
      final source = await connected(gateway, clock: clock);
      final seen = <SourceState>[];
      final sub = source.status.listen((s) => seen.add(s.state));

      await source.fetch(dayAgo, now);
      expect(source.currentDiagnostics.status.state, SourceState.connected);

      clock.advance(const Duration(hours: 1));
      await source.fetch(clock().subtract(const Duration(hours: 2)), clock());
      expect(source.currentDiagnostics.status.state, SourceState.stale);

      // A backfill of old data does not clear stale.
      await source.fetch(dayAgo, dayAgo.add(const Duration(hours: 1)));
      expect(source.currentDiagnostics.status.state, SourceState.stale);

      gateway.addSeries(
        start: clock().subtract(const Duration(minutes: 3)),
        count: 1,
      );
      await source.fetch(clock().subtract(const Duration(hours: 2)), clock());
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, [
        SourceState.connected,
        SourceState.stale,
        SourceState.connected,
      ]);
    });

    test('a store error sets the status and rethrows; next success clears '
        'it', () async {
      final gateway = gatewayWithDay(HealthPlatform.healthConnect);
      final source = await connected(gateway);
      gateway.failure = const SourceException(SourceErrorKind.rateLimited);
      await expectLater(
        source.fetch(dayAgo, now),
        throwsA(isA<SourceException>()),
      );
      expect((await source.status.first).error, SourceErrorKind.rateLimited);
      expect(source.currentDiagnostics.lastError, contains('rateLimited'));

      gateway.failure = null;
      expect(await source.fetch(dayAgo, now), hasLength(288));
      expect((await source.status.first).state, SourceState.connected);
      expect(source.currentDiagnostics.lastError, isNull);
    });

    test(
      'Health Connect access turned off becomes a permission error',
      () async {
        final gateway = gatewayWithDay(HealthPlatform.healthConnect);
        final source = await connected(gateway);
        gateway.readDenied = true;
        await expectLater(
          source.fetch(dayAgo, now),
          throwsA(
            isA<SourceException>().having(
              (e) => e.kind,
              'kind',
              SourceErrorKind.permissionDenied,
            ),
          ),
        );
        expect(
          (await source.status.first).error,
          SourceErrorKind.permissionDenied,
        );
      },
    );

    test('records diagnostics for the last fetch', () async {
      final gateway = gatewayWithDay(HealthPlatform.appleHealth)
        ..glucose.add(
          HealthGlucoseSample(
            id: 'fs',
            time: now.subtract(const Duration(minutes: 7)),
            value: 140,
            unit: HealthGlucoseUnit.mgdl,
            sourceId: 'com.apple.Health',
            sourceName: 'Health',
            userEntered: true,
          ),
        );
      final source = await connected(gateway);
      await source.fetch(dayAgo, now);
      final d = source.currentDiagnostics;
      expect(d.platform, HealthPlatform.appleHealth);
      expect(d.lastFetchAt, now);
      expect(d.lastWindow, TimeRange(dayAgo, now));
      expect(d.lastReport!.kept, 288);
      expect(d.lastReport!.userEntered, 1);
      expect(d.lastReport!.writers, {'Sensor app': 288});
      expect(d.newestReading!.time.isAfter(dayAgo), isTrue);
      final json = d.toJson();
      expect(json['platform'], 'Apple Health');
      expect(json['access'], 'unknown');
      expect((json['lastReport']! as Map)['userEntered'], 1);
      // Shareable: counts only, no values, times of readings or app names.
      expect((json['lastReport']! as Map)['writers'], 1);
      expect(json['hasReadings'], isTrue);
      final text = jsonEncode(json);
      expect(text, isNot(contains('Sensor app')));
      expect(text, isNot(contains('mg/dL')));
      expect(text, isNot(contains(d.newestReading!.time.toIso8601String())));
    });

    test('disconnect forgets setup but leaves system access alone', () async {
      final gateway = gatewayWithDay(HealthPlatform.appleHealth);
      final store = InMemorySecretStore({
        HealthGlucoseSource.connectedKey: 'true',
      });
      final source = HealthGlucoseSource(
        gateway: gateway,
        clock: FakeClock(now).call,
        store: store,
      );
      await source.restore();
      await source.disconnect();
      expect(store.values, isEmpty);
      expect((await source.status.first).state, SourceState.needsSetup);

      final restarted = HealthGlucoseSource(
        gateway: gateway,
        clock: FakeClock(now).call,
        store: store,
      );
      await restarted.restore();
      expect((await restarted.status.first).state, SourceState.needsSetup);
    });

    test('is not live', () async {
      final source = await connected(
        gatewayWithDay(HealthPlatform.appleHealth),
      );
      expect(source.capabilities.live, isFalse);
      expect(await source.watch().toList(), isEmpty);
    });
  });
}
