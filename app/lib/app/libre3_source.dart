import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show XZDecoder;
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sensor_radio/sensor_radio.dart';
import 'package:source_libre3_ble/source_libre3_ble.dart';
import 'package:source_librelinkup/source_librelinkup.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

/// Where the file a Libre 3 connection needs is, from build-time defines.
/// It is not part of this project; a build without them offers no direct
/// connection.
const _credentialUrls = String.fromEnvironment('STEADY_LIBRE3_FILE_URLS');
const _credentialSha256 = String.fromEnvironment('STEADY_LIBRE3_FILE_SHA256');

/// Libre 3 over Bluetooth, or null when this build cannot do it.
///
/// A sensor only accepts the account it was started with. That account is
/// the one LibreLinkUp shows readings of, so [libreLinkUp] must be signed
/// in to pair.
Libre3BleSource? createLibre3Source({
  required Clock clock,
  required SecretStore store,
  required LibreLinkUpSource? libreLinkUp,
  required void Function(String message) log,
}) {
  if (_credentialUrls.isEmpty || _credentialSha256.isEmpty) return null;
  final central = createBleCentral(log: log);
  final reader = createLibre3NfcReader(
    prompt: 'Hold the top of your phone against the sensor.',
    log: log,
  );
  if (central == null || reader == null) return null;
  return Libre3BleSource(
    transport: CentralLibre3Transport(central),
    authorizer: Libre3Handshake(
      credentials: DownloadedLibre3Credentials(
        urls: [for (final u in _credentialUrls.split('|')) Uri.parse(u)],
        sha256Hex: _credentialSha256,
        store: store,
        log: log,
      ),
      log: log,
    ),
    pairer: NfcLibre3Pairer(
      reader: reader,
      clock: clock,
      receiverIds: () async =>
          libre3ReceiverIds(libreLinkUp?.account?.personId),
    ),
    canPair: () async => libreLinkUp?.account?.personId != null,
    store: SecretLibre3PairingStore(store),
    clock: clock,
    log: log,
  );
}

/// The ids a sensor started by the account [accountId] may know, by which
/// app started it; none without an account.
@visibleForTesting
List<int> libre3ReceiverIds(String? accountId) => [
  if (accountId != null)
    for (final d in ReceiverIdDerivation.values) receiverIdFor(accountId, d),
];

/// How a direct connection is offered in the source list.
SourceOption libre3Option(Libre3BleSource source) => SourceOption(
  source: source,
  name: 'Libre 3 over Bluetooth',
  description:
      'Reads your sensor directly, every minute and without the internet. '
      'The official app stops receiving readings.',
  tag: 'Test',
);

/// The paired sensor, kept with the phone's other secrets.
final class SecretLibre3PairingStore implements Libre3PairingStore {
  SecretLibre3PairingStore(this._store);

  static const storeKey = 'libre3.pairing';

  final SecretStore _store;

  @override
  Future<Libre3Pairing?> load() async {
    final text = await _store.read(storeKey);
    if (text == null) return null;
    try {
      return Libre3Pairing.fromJson(jsonDecode(text) as Map<String, Object?>);
    } on Object {
      // Not something this version wrote: pair again.
      return null;
    }
  }

  @override
  Future<void> save(Libre3Pairing pairing) =>
      _store.write(storeKey, jsonEncode(pairing.toJson()));

  @override
  Future<void> clear() => _store.delete(storeKey);
}

/// Downloads the file once, checks it against a known fingerprint and keeps
/// it on the phone. Anything that does not match is thrown away unread.
final class DownloadedLibre3Credentials implements Libre3CredentialSource {
  DownloadedLibre3Credentials({
    required this._urls,
    required this._sha256Hex,
    required this._store,
    http.Client Function()? client,
    this.timeout = const Duration(seconds: 20),
    void Function(String message)? log,
  }) : _client = client ?? http.Client.new,
       _log = log ?? ((_) {});

  static const storeKey = 'libre3.file';

  /// Far more than the file needs.
  static const maxBytes = 1 << 20;

  final List<Uri> _urls;
  final String _sha256Hex;
  final SecretStore _store;
  final http.Client Function() _client;
  final Duration timeout;
  final void Function(String) _log;

  @override
  Future<List<Libre3AppCredential>> load() async {
    final kept = await _store.read(storeKey);
    if (kept != null && _matches(utf8.encode(kept))) return _parse(kept);
    var reached = false;
    final client = _client();
    try {
      for (final url in _urls) {
        try {
          final packed = await _get(client, url).timeout(timeout);
          reached = true;
          final bytes = XZDecoder().decodeBytes(packed);
          if (!_matches(bytes)) {
            _log('${url.host}: not the expected file');
            continue;
          }
          final text = utf8.decode(bytes);
          final parsed = _parse(text);
          await _store.write(storeKey, text);
          return parsed;
        } on SourceException {
          rethrow;
        } on Object catch (e) {
          _log('${url.host}: ${e.runtimeType}');
        }
      }
    } finally {
      client.close();
    }
    throw SourceException(
      reached ? SourceErrorKind.unavailable : SourceErrorKind.network,
      'the file needed to connect could not be downloaded',
    );
  }

  Future<Uint8List> _get(http.Client client, Uri url) async {
    final response = await client.send(http.Request('GET', url));
    if (response.statusCode != 200) {
      throw http.ClientException('status ${response.statusCode}', url);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) {
        throw http.ClientException('too large', url);
      }
    }
    return bytes.takeBytes();
  }

  bool _matches(List<int> bytes) =>
      sha256.convert(bytes).toString() == _sha256Hex.toLowerCase();

  static List<Libre3AppCredential> _parse(String text) {
    try {
      return Libre3AppCredential.listFromJson(text);
    } on FormatException catch (e) {
      throw SourceException(SourceErrorKind.unavailable, e.message);
    }
  }
}
