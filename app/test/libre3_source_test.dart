import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_libre3_ble/testing.dart';
import 'package:steady/app/dependencies.dart';
import 'package:steady/app/libre3_source.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_core/testing.dart';

String _hex(Iterable<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// A file in the right shape around a key made for this test.
String _file() {
  final key = Uint8List(32)..[31] = 7;
  final certificate = Uint8List(162)..setRange(33, 98, P256.publicKey(key));
  return jsonEncode({
    'format': 1,
    'curve': 'P-256',
    'identities': [
      {
        'label': 'test',
        'privateKeyHex': _hex(key),
        'certificateHex': _hex(certificate),
      },
    ],
  });
}

void main() {
  group('the downloaded file', () {
    final file = _file();
    final packed = XZEncoder().encodeBytes(utf8.encode(file));
    final fingerprint = sha256.convert(utf8.encode(file)).toString();
    final first = Uri.parse('https://one.example/file');
    final second = Uri.parse('https://two.example/file');

    late InMemorySecretStore store;
    late List<String> asked;
    late List<String> log;
    setUp(() {
      store = InMemorySecretStore();
      asked = [];
      log = [];
    });

    DownloadedLibre3Credentials source(
      Future<http.Response> Function(http.Request r) answer,
    ) => DownloadedLibre3Credentials(
      urls: [first, second],
      sha256Hex: fingerprint,
      store: store,
      log: log.add,
      client: () => MockClient((r) {
        asked.add(r.url.host);
        return answer(r);
      }),
    );

    Matcher fails(SourceErrorKind kind) =>
        throwsA(isA<SourceException>().having((e) => e.kind, 'kind', kind));

    test('is downloaded once, checked and kept', () async {
      final s = source((_) async => http.Response.bytes(packed, 200));
      expect((await s.load()).single.label, 'test');
      expect((await s.load()).single.label, 'test');
      expect(asked, ['one.example']);
    });

    test('comes from the next place when one is down', () async {
      final s = source(
        (r) async => r.url == first
            ? http.Response('', 503)
            : http.Response.bytes(packed, 200),
      );
      expect(await s.load(), hasLength(1));
      expect(asked, ['one.example', 'two.example']);
    });

    test('is refused and not kept when it is another file', () async {
      final other = XZEncoder().encodeBytes(utf8.encode('$file '));
      final s = source((_) async => http.Response.bytes(other, 200));
      await expectLater(s.load(), fails(SourceErrorKind.unavailable));
      expect(await store.read(DownloadedLibre3Credentials.storeKey), isNull);
      expect(log, contains('one.example: not the expected file'));
    });

    test('a kept file that changed is downloaded again', () async {
      await store.write(DownloadedLibre3Credentials.storeKey, '{}');
      final s = source((_) async => http.Response.bytes(packed, 200));
      expect(await s.load(), hasLength(1));
      expect(asked, hasLength(1));
    });

    test('nothing readable or too much is refused', () async {
      for (final body in [
        utf8.encode('<html>'),
        Uint8List(DownloadedLibre3Credentials.maxBytes + 1),
      ]) {
        final s = source((_) async => http.Response.bytes(body, 200));
        await expectLater(s.load(), throwsA(isA<SourceException>()));
      }
    });

    test('without internet it says so', () async {
      final s = source((_) async => throw http.ClientException('offline'));
      await expectLater(s.load(), fails(SourceErrorKind.network));
    });
  });

  group('the paired sensor', () {
    test('is kept and forgotten', () async {
      final store = SecretLibre3PairingStore(InMemorySecretStore());
      expect(await store.load(), isNull);
      await store.save(testPairing);
      expect((await store.load())!.toJson(), testPairing.toJson());
      await store.clear();
      expect(await store.load(), isNull);
    });

    test('that cannot be read means pairing again', () async {
      final secrets = InMemorySecretStore();
      await secrets.write(SecretLibre3PairingStore.storeKey, '{oops');
      expect(await SecretLibre3PairingStore(secrets).load(), isNull);
    });
  });

  test('an account gives one id for each app that may have started it', () {
    final ids = libre3ReceiverIds('00000000-1111-2222-3333-444444444444');
    expect(ids.toSet(), hasLength(ReceiverIdDerivation.values.length));
    expect(libre3ReceiverIds(null), isEmpty);
  });

  test('without the file addresses the build offers no connection', () {
    expect(
      createLibre3Source(
        clock: DateTime.now,
        store: InMemorySecretStore(),
        libreLinkUp: null,
        log: (_) {},
      ),
      isNull,
    );
  });

  test('offered in test builds, or while it is in use', () {
    final test = FeatureFlags(profile: BuildProfile.test);
    final off = FeatureFlags(
      profile: BuildProfile.test,
      overrides: {'libre3_ble': false},
    );
    expect(offerLibre3(test, null), isTrue);
    expect(offerLibre3(off, null), isFalse);
    expect(offerLibre3(off, SourceId.libre3Ble), isTrue);
    expect(offerLibre3(FeatureFlags.store(), null), isFalse);
  });
}
