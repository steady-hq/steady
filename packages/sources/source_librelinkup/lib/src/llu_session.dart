import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import 'llu_api.dart';

/// Everything the source needs to read glucose again after a restart. It
/// holds the password, so it lives only in the [SecretStore] (Keychain or
/// Keystore) and is never logged: [toString] leaves the secrets out.
@immutable
final class LluSession {
  const LluSession({
    required this.email,
    required this.password,
    required this.region,
    required this.userId,
    required this.token,
    required this.expires,
    required this.patientId,
    required this.patientName,
    this.people = const [],
  });

  final String email;
  final String password;
  final String? region;
  final String userId;
  final String token;
  final DateTime expires;
  final String patientId;
  final String patientName;

  /// Everyone the account follows, as last seen; [patientId] is one of
  /// them. Empty in a session saved before the list was kept.
  final List<SharedPerson> people;

  LluAuth get auth => LluAuth(region: region, token: token, userId: userId);

  LluSession copyWith({
    String? region,
    String? userId,
    String? token,
    DateTime? expires,
    String? patientId,
    String? patientName,
    List<SharedPerson>? people,
  }) => LluSession(
    email: email,
    password: password,
    region: region ?? this.region,
    userId: userId ?? this.userId,
    token: token ?? this.token,
    expires: expires ?? this.expires,
    patientId: patientId ?? this.patientId,
    patientName: patientName ?? this.patientName,
    people: people ?? this.people,
  );

  /// The one [SecretStore] key the session is kept under.
  static const storeKey = 'source_librelinkup.session';

  static Future<LluSession?> read(SecretStore store) async {
    final raw = await store.read(storeKey);
    if (raw == null) return null;
    try {
      final m = (jsonDecode(raw) as Map).cast<String, Object?>();
      return LluSession(
        email: m['email']! as String,
        password: m['password']! as String,
        region: m['region'] as String?,
        userId: m['userId']! as String,
        token: m['token']! as String,
        expires: DateTime.fromMillisecondsSinceEpoch(
          (m['expires']! as num).toInt(),
          isUtc: true,
        ),
        patientId: m['patientId']! as String,
        patientName: (m['patientName'] as String?) ?? '',
        people: [
          for (final p in (m['people'] as List?) ?? const [])
            SharedPerson(
              id: (p as Map)['id']! as String,
              name: (p['name'] as String?) ?? '',
            ),
        ],
      );
    } on Object {
      return null;
    }
  }

  Future<void> write(SecretStore store) => store.write(
    storeKey,
    jsonEncode({
      'email': email,
      'password': password,
      'region': region,
      'userId': userId,
      'token': token,
      'expires': expires.millisecondsSinceEpoch,
      'patientId': patientId,
      'patientName': patientName,
      'people': [
        for (final p in people) {'id': p.id, 'name': p.name},
      ],
    }),
  );

  @override
  String toString() => 'LluSession(region: ${region ?? 'global'})';
}
