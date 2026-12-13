import 'dart:async';
import 'dart:convert';

import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:source_librelinkup/testing.dart';
import 'package:steady_core/contracts.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2026, 11, 30, 17, 41);

({
  LibreLinkUpSource source,
  FakeLibreLinkUpServer server,
  InMemorySecretStore store,
  FakeClock clock,
})
_setup({
  FakeLibreLinkUpServer Function(FakeClock clock)? server,
  InMemorySecretStore? store,
}) {
  final clock = FakeClock(_now);
  final s = server?.call(clock) ?? FakeLibreLinkUpServer(clock: clock.call);
  final secrets = store ?? InMemorySecretStore();
  return (
    source: LibreLinkUpSource(
      client: s.client,
      clock: clock.call,
      store: secrets,
    ),
    server: s,
    store: secrets,
    clock: clock,
  );
}

Future<void> _signIn(
  LibreLinkUpSource source, {
  String email = 'follower@example.com',
  String password = 'correct horse',
}) async {
  final flow = source.createSetupFlow();
  await flow.submit(SetupFieldsInput({'email': email, 'password': password}));
  while (flow.current is SetupInfo) {
    await flow.submit(const SetupContinue());
  }
  expect(flow.current, isA<SetupDone>());
  await flow.cancel();
}

void main() {
  glucoseSourceContract(
    name: 'LibreLinkUpSource',
    window: TimeRange(
      _now.subtract(const Duration(hours: 12)),
      _now.add(const Duration(minutes: 1)),
    ),
    create: () async {
      final s = _setup();
      await _signIn(s.source);
      return s.source;
    },
    emitLive: (source) => (source as LibreLinkUpSource).poll(),
    dispose: (source) => (source as LibreLinkUpSource).dispose(),
  );

  group('setup', () {
    test('says which account it signed in with, and forgets it', () async {
      final s = _setup();
      await s.source.restore();
      expect(s.source.account, isNull);
      await _signIn(s.source);
      expect(
        s.source.account,
        const SourceAccount(
          email: 'follower@example.com',
          sharedBy: 'Alex',
          people: [SharedPerson(id: 'patient-1', name: 'Alex')],
          personId: 'patient-1',
        ),
      );
      expect(s.source.account!.canChoosePerson, isFalse);
      final again = LibreLinkUpSource(
        client: s.server.client,
        clock: s.clock.call,
        store: s.store,
      );
      await again.restore();
      expect(again.account?.email, 'follower@example.com');
      await again.disconnect();
      expect(again.account, isNull);
      await again.dispose();
      await s.source.dispose();
    });

    test('the sign-in step explains how to get an account', () {
      final step = LluTexts.signIn();
      expect(step.actionLabel, 'Sign In');
      expect(step.helpTitle, 'Don’t have a LibreLinkUp account yet?');
      expect(step.helpSteps, hasLength(3));
    });

    test('signs in through the region redirect and both documents', () async {
      final s = _setup(
        server: (c) =>
            FakeLibreLinkUpServer(clock: c.call, pendingSteps: ['tou', 'pp']),
      );
      await s.source.restore();
      expect((await s.source.status.first).state, SourceState.needsSetup);

      final flow = s.source.createSetupFlow();
      final first = flow.current as SetupCredentials;
      expect(first.fields.map((f) => f.kind), [
        SetupFieldKind.email,
        SetupFieldKind.password,
      ]);
      final seen = <SetupStep>[];
      final sub = flow.steps.listen(seen.add);

      await flow.submit(
        const SetupFieldsInput({
          'email': ' follower@example.com ',
          'password': 'correct horse',
        }),
      );
      expect(
        flow.current,
        isA<SetupInfo>().having((s) => s.title, 'title', contains('terms')),
      );
      await flow.submit(const SetupContinue());
      expect(
        flow.current,
        isA<SetupInfo>().having((s) => s.title, 'title', contains('privacy')),
      );
      await flow.submit(const SetupContinue());
      expect(flow.current, isA<SetupDone>());
      expect(flow.current.body, contains('Alex'));
      expect(flow.current.body, contains('Found 144 readings'));
      expect(seen.whereType<SetupSearching>(), isNotEmpty);
      await sub.cancel();
      await flow.cancel();

      expect((await s.source.status.first).state, SourceState.connected);
      expect(s.server.requests.map((r) => r.host).toSet(), {
        'api.libreview.io',
        'api-eu.libreview.io',
      });
      expect(s.source.currentDiagnostics.region, 'eu');
    });

    test('empty fields ask again without a request', () async {
      final s = _setup();
      final flow = s.source.createSetupFlow();
      await flow.submit(
        const SetupFieldsInput({'email': 'a@b.c', 'password': ''}),
      );
      final step = flow.current as SetupCredentials;
      expect(step.errorText, LluTexts.missingFields);
      expect(step.fields.first.initialValue, 'a@b.c');
      expect(s.server.requests, isEmpty);
    });

    test('a wrong password asks again and keeps the email', () async {
      final s = _setup();
      final flow = s.source.createSetupFlow();
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'nope',
        }),
      );
      final step = flow.current as SetupCredentials;
      expect(step.errorText, LluTexts.wrongPassword);
      expect(step.fields.first.initialValue, 'follower@example.com');
      expect(await s.store.read(LluSession.storeKey), isNull);

      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'correct horse',
        }),
      );
      expect(flow.current, isA<SetupDone>());
    });

    test(
      'a lockout fails with retry, and retry signs in once it lifts',
      () async {
        final s = _setup();
        s.server.lockedOut = true;
        final flow = s.source.createSetupFlow();
        await flow.submit(
          const SetupFieldsInput({
            'email': 'follower@example.com',
            'password': 'correct horse',
          }),
        );
        expect(
          flow.current,
          isA<SetupFailed>().having(
            (f) => f.kind,
            'kind',
            SourceErrorKind.rateLimited,
          ),
        );
        s.server.lockedOut = false;
        await flow.submit(const SetupRetry());
        expect(flow.current, isA<SetupDone>());
      },
    );

    test('offline fails as network', () async {
      final s = _setup();
      s.server.offline = true;
      final flow = s.source.createSetupFlow();
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'correct horse',
        }),
      );
      expect(
        flow.current,
        isA<SetupFailed>().having(
          (f) => f.kind,
          'kind',
          SourceErrorKind.network,
        ),
      );
    });

    test('an account that follows no one says how to share', () async {
      final s = _setup(
        server: (c) => FakeLibreLinkUpServer(clock: c.call, connections: []),
      );
      final flow = s.source.createSetupFlow();
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'correct horse',
        }),
      );
      expect(flow.current, same(LluTexts.noConnections));
      expect(await s.store.read(LluSession.storeKey), isNull);
    });

    test('with several people it shows the first and says so', () async {
      final s = _setup(
        server: (c) => FakeLibreLinkUpServer(
          clock: c.call,
          connections: [
            (id: 'p1', firstName: 'Sam'),
            (id: 'p2', firstName: 'Kim'),
          ],
        ),
      );
      final flow = s.source.createSetupFlow();
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'correct horse',
        }),
      );
      expect(flow.current.body, contains('Sam'));
      expect(flow.current.body, contains('follows 2 people'));
      expect(flow.current.body, contains('choose them under Shared by'));
      final graphs = s.server.requests.where((r) => r.path.endsWith('/graph'));
      expect(graphs.single.path, '/llu/connections/p1/graph');
    });

    test('an account on the global host needs no redirect', () async {
      final s = _setup(
        server: (c) => FakeLibreLinkUpServer(clock: c.call, region: null),
      );
      await _signIn(s.source);
      expect(s.server.requests.map((r) => r.host).toSet(), {
        'api.libreview.io',
      });
      expect(s.source.currentDiagnostics.region, isNull);
    });
  });

  group('session', () {
    test('a restart restores the sign-in without network', () async {
      final s = _setup();
      await _signIn(s.source);
      final before = s.server.requests.length;
      final again = LibreLinkUpSource(
        client: s.server.client,
        clock: s.clock.call,
        store: s.store,
      );
      await again.restore();
      expect((await again.status.first).state, SourceState.connected);
      expect(s.server.requests.length, before);
      expect(
        await again.fetch(_now.subtract(const Duration(hours: 1)), _now),
        isNotEmpty,
      );
      expect(s.server.logins, 2, reason: 'redirect + region, once');
    });

    test('a refused token signs in again once and retries', () async {
      final s = _setup();
      await _signIn(s.source);
      s.server.expireTokens();
      s.clock.advance(const Duration(minutes: 1));
      final readings = await s.source.fetch(
        _now.subtract(const Duration(hours: 1)),
        s.clock(),
      );
      expect(readings, isNotEmpty);
      expect(
        s.server.logins,
        3,
        reason: 'one more sign-in, straight to the region',
      );
      expect((await s.source.status.first).state, SourceState.connected);
    });

    test('an expired ticket signs in again before asking', () async {
      final s = _setup(
        server: (c) => FakeLibreLinkUpServer(
          clock: c.call,
          tokenLifetime: const Duration(hours: 1),
        ),
      );
      await _signIn(s.source);
      s.clock.advance(const Duration(hours: 2));
      await s.source.fetch(
        s.clock().subtract(const Duration(hours: 1)),
        s.clock(),
      );
      expect(s.server.logins, 3);
      final graphs = s.server.requests.where((r) => r.path.endsWith('/graph'));
      expect(
        graphs.last.headers['authorization'],
        isNot(graphs.first.headers['authorization']),
      );
    });

    test('a changed password makes the source authFailed', () async {
      final s = _setup();
      await _signIn(s.source);
      final changed = FakeLibreLinkUpServer(
        clock: s.clock.call,
        password: 'new one',
      );
      final source = LibreLinkUpSource(
        client: changed.client,
        clock: s.clock.call,
        store: s.store,
      );
      await source.restore();
      await expectLater(
        source.fetch(_now.subtract(const Duration(hours: 1)), _now),
        throwsA(
          isA<SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.authFailed,
          ),
        ),
      );
      final status = await source.status.first;
      expect(status.error, SourceErrorKind.authFailed);
    });

    test('a renewed ticket is kept in the store and used next', () async {
      final s = _setup();
      await _signIn(s.source);
      Future<String> stored() async => (await LluSession.read(s.store))!.token;
      final before = await stored();
      s.server.rotateTokens = true;
      s.clock.advance(const Duration(minutes: 1));
      await s.source.fetch(_now, s.clock());
      final renewed = await stored();
      expect(renewed, isNot(before));
      s.clock.advance(const Duration(minutes: 1));
      await s.source.fetch(_now, s.clock());
      expect(
        s.server.requests.last.headers['authorization'],
        'Bearer $renewed',
      );
    });

    test('disconnect forgets email, password and token', () async {
      final s = _setup();
      await _signIn(s.source);
      expect(
        await s.store.read(LluSession.storeKey),
        contains('correct horse'),
      );
      await s.source.disconnect();
      expect(await s.store.read(LluSession.storeKey), isNull);
      expect((await s.source.status.first).state, SourceState.needsSetup);
      await expectLater(
        s.source.fetch(_now.subtract(const Duration(hours: 1)), _now),
        throwsA(isA<SourceException>()),
      );
    });
  });

  group('followed people', () {
    FakeLibreLinkUpServer twoPeople(FakeClock c) => FakeLibreLinkUpServer(
      clock: c.call,
      connections: [(id: 'p1', firstName: 'Sam'), (id: 'p2', firstName: 'Kim')],
      valuesFor: {'p1': (_) => 100, 'p2': (_) => 200},
    );
    final window = TimeRange(
      _now.subtract(const Duration(hours: 12)),
      _now.add(const Duration(minutes: 1)),
    );

    test('lists everyone the account follows, the first one shown', () async {
      final s = _setup(server: twoPeople);
      await _signIn(s.source);
      final account = s.source.account!;
      expect(account.people, const [
        SharedPerson(id: 'p1', name: 'Sam'),
        SharedPerson(id: 'p2', name: 'Kim'),
      ]);
      expect(account.personId, 'p1');
      expect(account.sharedBy, 'Sam');
      expect(account.canChoosePerson, isTrue);
      await s.source.dispose();
    });

    test('choosing someone else reads their glucose from then on', () async {
      final s = _setup(server: twoPeople);
      await _signIn(s.source);
      final before = await s.source.fetch(window.start, window.end);
      expect(before.map((r) => r.mgdl).toSet(), {100});

      await s.source.choosePerson('p2');
      expect(s.source.account!.personId, 'p2');
      expect(s.source.account!.sharedBy, 'Kim');
      // No cached graph of the person before.
      final after = await s.source.fetch(window.start, window.end);
      expect(after.map((r) => r.mgdl).toSet(), {200});
      expect(s.server.requests.last.path, '/llu/connections/p2/graph');

      // The live poll starts again for the new person.
      final live = <GlucoseReading>[];
      final sub = s.source.watch().listen(live.addAll);
      await s.source.poll();
      await pumpEventQueue();
      expect(live, isNotEmpty);
      expect(live.every((r) => r.mgdl == 200), isTrue);
      await sub.cancel();

      // The choice survives a restart.
      final again = LibreLinkUpSource(
        client: s.server.client,
        clock: s.clock.call,
        store: s.store,
      );
      await again.restore();
      expect(again.account!.personId, 'p2');
      expect(again.account!.people, hasLength(2));
      await again.dispose();
      await s.source.dispose();
    });

    test('choosing the person shown or a stranger changes nothing', () async {
      final s = _setup(server: twoPeople);
      await _signIn(s.source);
      final requests = s.server.requests.length;
      await s.source.choosePerson('p1');
      expect(s.server.requests.length, requests);
      await expectLater(s.source.choosePerson('p9'), throwsArgumentError);
      expect(s.source.account!.personId, 'p1');
      await s.source.dispose();
    });

    test(
      'refreshPeople picks up a new person, at most every few minutes',
      () async {
        final clock = FakeClock(_now);
        final connections = [(id: 'p1', firstName: 'Sam')];
        final server = FakeLibreLinkUpServer(
          clock: clock.call,
          connections: connections,
        );
        final source = LibreLinkUpSource(
          client: server.client,
          clock: clock.call,
          store: InMemorySecretStore(),
        );
        await _signIn(source);
        expect(source.account!.canChoosePerson, isFalse);
        connections.add((id: 'p2', firstName: 'Kim'));

        await source.refreshPeople();
        expect(source.account!.people, hasLength(1), reason: 'just signed in');

        clock.advance(const Duration(minutes: 6));
        await source.refreshPeople();
        expect(source.account!.people, hasLength(2));
        expect(source.account!.personId, 'p1');

        // A failure keeps the list as it was.
        clock.advance(const Duration(minutes: 6));
        server.offline = true;
        await source.refreshPeople();
        expect(source.account!.people, hasLength(2));
        await source.dispose();
      },
    );

    test('two people with one first name are told apart by last name', () {
      expect(
        sharedPeople(const [
          LluConnection(patientId: 'a', firstName: 'Sam', lastName: 'Lee'),
          LluConnection(patientId: 'b', firstName: 'Sam', lastName: 'Park'),
          LluConnection(patientId: 'c', firstName: 'Kim', lastName: 'Park'),
        ]),
        const [
          SharedPerson(id: 'a', name: 'Sam Lee'),
          SharedPerson(id: 'b', name: 'Sam Park'),
          SharedPerson(id: 'c', name: 'Kim'),
        ],
      );
    });

    test('a session saved before people were kept still restores', () async {
      final store = InMemorySecretStore();
      await store.write(
        LluSession.storeKey,
        jsonEncode({
          'email': 'follower@example.com',
          'password': 'correct horse',
          'region': 'eu',
          'userId': 'u',
          'token': 't',
          'expires': _now.add(const Duration(days: 1)).millisecondsSinceEpoch,
          'patientId': 'p1',
          'patientName': 'Sam',
        }),
      );
      final s = _setup(store: store);
      await s.source.restore();
      expect(s.source.account!.personId, 'p1');
      expect(s.source.account!.people, isEmpty);
      expect(s.source.account!.canChoosePerson, isFalse);
      await s.source.dispose();
    });
  });

  group('fetch and live', () {
    test('reuses a fresh graph instead of asking again', () async {
      final s = _setup();
      await _signIn(s.source);
      final graphs = s.server.requests
          .where((r) => r.path.endsWith('/graph'))
          .length;
      await s.source.fetch(_now.subtract(const Duration(hours: 2)), _now);
      await s.source.fetch(_now.subtract(const Duration(hours: 1)), _now);
      expect(
        s.server.requests.where((r) => r.path.endsWith('/graph')).length,
        graphs,
      );
      s.clock.advance(const Duration(minutes: 1));
      await s.source.fetch(_now, s.clock());
      expect(
        s.server.requests.where((r) => r.path.endsWith('/graph')).length,
        graphs + 1,
      );
    });

    test('history every 5 minutes and one live value with its trend', () async {
      final s = _setup();
      await _signIn(s.source);
      final readings = await s.source.fetch(
        _now.subtract(const Duration(hours: 12)),
        _now.add(const Duration(minutes: 1)),
      );
      final live = readings.where((r) => r.kind == ReadingKind.live).toList();
      expect(live.single.time, _now);
      expect(live.single.trend, Trend.flat);
      final history = readings
          .where((r) => r.kind == ReadingKind.history)
          .toList();
      expect(history.first.time.minute % 5, 0);
      expect(
        history[1].time.difference(history[0].time),
        const Duration(minutes: 5),
      );
    });

    test('poll delivers each new value once', () async {
      final s = _setup();
      await _signIn(s.source);
      final batches = <List<GlucoseReading>>[];
      final sub = s.source.watch().listen(batches.add);
      await s.source.poll();
      await s.source.poll();
      await pumpEventQueue();
      expect(batches, hasLength(1));
      expect(batches.single.last.kind, ReadingKind.live);
      s.clock.advance(const Duration(minutes: 1));
      await s.source.poll();
      await pumpEventQueue();
      expect(batches, hasLength(2));
      expect(batches.last.single.time, _now.add(const Duration(minutes: 1)));
      await sub.cancel();
      await s.source.dispose();
    });

    test('rate limiting pauses requests, then recovers', () async {
      final s = _setup();
      await _signIn(s.source);
      s.clock.advance(const Duration(minutes: 1));
      s.server.rateLimitNext = 1;
      await s.source.poll();
      expect((await s.source.status.first).error, SourceErrorKind.rateLimited);
      final count = s.server.requests.length;
      s.clock.advance(const Duration(minutes: 1));
      await s.source.poll();
      expect(s.server.requests.length, count, reason: 'paused');
      s.clock.advance(const Duration(minutes: 5));
      await s.source.poll();
      expect((await s.source.status.first).state, SourceState.connected);
    });

    test('schema drift is unavailable with the field named', () async {
      final s = _setup();
      await _signIn(s.source);
      s.server.driftGraphSchema = true;
      s.clock.advance(const Duration(minutes: 1));
      await expectLater(
        s.source.fetch(_now, s.clock()),
        throwsA(
          isA<SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.unavailable,
          ),
        ),
      );
      expect(s.source.currentDiagnostics.lastError, contains('data.graphData'));
    });

    test(
      'a server error marks the source and the next fetch recovers',
      () async {
        final s = _setup();
        await _signIn(s.source);
        s.server.failNextWith = 503;
        s.clock.advance(const Duration(minutes: 1));
        await expectLater(
          s.source.fetch(_now, s.clock()),
          throwsA(isA<SourceException>()),
        );
        expect(
          (await s.source.status.first).error,
          SourceErrorKind.unavailable,
        );
        await s.source.fetch(_now, s.clock());
        expect((await s.source.status.first).state, SourceState.connected);
      },
    );

    test('goes stale when the newest value is old, and back', () async {
      var shift = 0;
      final s = _setup(
        server: (c) => FakeLibreLinkUpServer(
          clock: () => c().subtract(Duration(minutes: shift)),
        ),
      );
      await _signIn(s.source);
      shift = 30;
      s.clock.advance(const Duration(minutes: 30));
      await s.source.fetch(
        s.clock().subtract(const Duration(hours: 1)),
        s.clock(),
      );
      expect((await s.source.status.first).state, SourceState.stale);
      shift = 0;
      s.clock.advance(const Duration(minutes: 1));
      await s.source.fetch(
        s.clock().subtract(const Duration(hours: 1)),
        s.clock(),
      );
      expect((await s.source.status.first).state, SourceState.connected);
    });
  });

  test(
    'statuses and diagnostics never contain credentials or tokens',
    () async {
      final s = _setup();
      final seen = <String>[];
      final subs = [
        s.source.status.listen((x) => seen.add('$x ${x.detail}')),
        s.source.diagnostics.listen((d) => seen.add(jsonEncode(d.toJson()))),
      ];
      final flow = s.source.createSetupFlow();
      final steps = flow.steps.listen((x) => seen.add('${x.title} ${x.body}'));
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'wrong pass',
        }),
      );
      await flow.submit(
        const SetupFieldsInput({
          'email': 'follower@example.com',
          'password': 'correct horse',
        }),
      );
      s.server.expireTokens();
      s.server.failNextWith = 500;
      s.clock.advance(const Duration(minutes: 1));
      await s.source
          .fetch(_now, s.clock())
          .catchError((_) => <GlucoseReading>[]);
      await pumpEventQueue();
      for (final sub in [...subs, steps]) {
        await sub.cancel();
      }
      final all = seen.join('\n');
      for (final secret in [
        'correct horse',
        'wrong pass',
        'follower@example.com',
        'token-',
        'patient-1',
        'user-7f3a',
      ]) {
        expect(all, isNot(contains(secret)), reason: secret);
      }
      expect(
        '${await LluSession.read(s.store)}',
        isNot(contains('correct horse')),
      );
    },
  );
}
