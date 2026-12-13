import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart' show SharedPerson;

import 'llu_mapping.dart';

/// A LibreLinkUp response that does not have the expected shape, for
/// example after Abbott changes the service. The message names the field
/// and never contains response values.
final class LluFormatException implements Exception {
  const LluFormatException(this.field);

  final String field;

  @override
  String toString() => 'Unexpected LibreLinkUp response at $field';
}

Map<String, Object?> _map(Object? v, String field) {
  if (v is Map) return v.cast<String, Object?>();
  throw LluFormatException(field);
}

List<Object?> _list(Object? v, String field) {
  if (v is List) return v.cast<Object?>();
  throw LluFormatException(field);
}

String _string(Object? v, String field) {
  if (v is String && v.isNotEmpty) return v;
  if (v is num) return '$v';
  throw LluFormatException(field);
}

num _num(Object? v, String field) {
  if (v is num) return v;
  if (v is String) {
    final parsed = num.tryParse(v);
    if (parsed != null) return parsed;
  }
  throw LluFormatException(field);
}

/// The session token LibreLinkUp hands out at sign-in and renews in the
/// `ticket` of later responses.
@immutable
final class LluTicket {
  const LluTicket({required this.token, required this.expires});

  final String token;

  /// When the token stops working, UTC.
  final DateTime expires;

  static LluTicket parse(Object? json, String field) {
    final m = _map(json, field);
    return LluTicket(
      token: _string(m['token'], '$field.token'),
      expires: DateTime.fromMillisecondsSinceEpoch(
        (_num(m['expires'], '$field.expires') * 1000).round(),
        isUtc: true,
      ),
    );
  }

  /// The ticket in a response, if it carries one.
  static LluTicket? maybe(Object? json, String field) {
    if (json == null) return null;
    try {
      return parse(json, field);
    } on LluFormatException {
      return null;
    }
  }
}

/// What a sign-in returned.
@immutable
sealed class LluLogin {
  const LluLogin();
}

/// Signed in.
final class LluLoggedIn extends LluLogin {
  const LluLoggedIn({required this.userId, required this.ticket});

  final String userId;
  final LluTicket ticket;
}

/// The account lives in another region; sign in again there.
final class LluRedirect extends LluLogin {
  const LluRedirect(this.region);

  final String region;
}

/// The account must accept a document (terms of use `tou`, privacy notice
/// `pp`) before it can read data.
final class LluStepRequired extends LluLogin {
  const LluStepRequired({required this.type, required this.token});

  /// The step's type, as LibreLinkUp names it (`tou`, `pp`, ...).
  final String type;

  /// The short-lived token that accepts the step.
  final String token;
}

/// Parses the `data` of a sign-in or step response whose status is 0 or 4.
LluLogin parseLogin(int status, Object? data) {
  final d = _map(data, 'data');
  if (d['redirect'] == true) {
    return LluRedirect(_string(d['region'], 'data.region'));
  }
  if (status == 4) {
    final step = _map(d['step'], 'data.step');
    return LluStepRequired(
      type: _string(step['type'], 'data.step.type'),
      token: LluTicket.parse(d['authTicket'], 'data.authTicket').token,
    );
  }
  final user = _map(d['user'], 'data.user');
  return LluLoggedIn(
    userId: _string(user['id'], 'data.user.id'),
    ticket: LluTicket.parse(d['authTicket'], 'data.authTicket'),
  );
}

/// One glucose value from LibreLinkUp.
@immutable
final class LluMeasurement {
  const LluMeasurement({
    required this.time,
    required this.mgdl,
    this.trendArrow,
  });

  /// From `FactoryTimestamp`, UTC.
  final DateTime time;

  /// From `ValueInMgPerDl`, whatever unit the account displays.
  final double mgdl;

  /// From `TrendArrow`, on the current measurement only.
  final int? trendArrow;

  static LluMeasurement parse(Object? json, String field) {
    final m = _map(json, field);
    final stamp = _string(m['FactoryTimestamp'], '$field.FactoryTimestamp');
    final time = parseFactoryTimestamp(stamp);
    if (time == null) throw LluFormatException('$field.FactoryTimestamp');
    final arrow = m['TrendArrow'];
    return LluMeasurement(
      time: time,
      mgdl: _num(m['ValueInMgPerDl'], '$field.ValueInMgPerDl').toDouble(),
      trendArrow: arrow is num ? arrow.toInt() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LluMeasurement &&
      other.time == time &&
      other.mgdl == mgdl &&
      other.trendArrow == trendArrow;

  @override
  int get hashCode => Object.hash(time, mgdl, trendArrow);
}

/// A person whose glucose this account follows.
@immutable
final class LluConnection {
  const LluConnection({
    required this.patientId,
    required this.firstName,
    this.lastName = '',
    this.current,
  });

  final String patientId;
  final String firstName;
  final String lastName;

  /// The latest value, when the sensor has sent one.
  final LluMeasurement? current;

  static LluConnection parse(Object? json, String field) {
    final m = _map(json, field);
    final first = m['firstName'];
    final last = m['lastName'];
    final current = m['glucoseMeasurement'] ?? m['glucoseItem'];
    return LluConnection(
      patientId: _string(m['patientId'], '$field.patientId'),
      firstName: first is String ? first : '',
      lastName: last is String ? last : '',
      current: current == null
          ? null
          : LluMeasurement.parse(current, '$field.glucoseMeasurement'),
    );
  }
}

List<LluConnection> parseConnections(Object? data) {
  final list = _list(data, 'data');
  return [
    for (var i = 0; i < list.length; i++)
      LluConnection.parse(list[i], 'data[$i]'),
  ];
}

/// The cloud graph: the current value and the recent sensor history.
@immutable
final class LluGraph {
  const LluGraph({required this.points, this.current});

  final List<LluMeasurement> points;
  final LluMeasurement? current;
}

LluGraph parseGraph(Object? data) {
  final d = _map(data, 'data');
  final points = _list(d['graphData'], 'data.graphData');
  final connection = d['connection'];
  final current = connection == null
      ? null
      : _map(connection, 'data.connection')['glucoseMeasurement'];
  return LluGraph(
    points: [
      for (var i = 0; i < points.length; i++)
        LluMeasurement.parse(points[i], 'data.graphData[$i]'),
    ],
    current: current == null
        ? null
        : LluMeasurement.parse(current, 'data.connection.glucoseMeasurement'),
  );
}

/// The people an account follows, as Steady names them: the first name,
/// or the full name where two share a first name. Service order is kept.
List<SharedPerson> sharedPeople(List<LluConnection> connections) {
  final firsts = <String, int>{};
  for (final c in connections) {
    final key = c.firstName.trim().toLowerCase();
    firsts[key] = (firsts[key] ?? 0) + 1;
  }
  return [
    for (final c in connections)
      SharedPerson(
        id: c.patientId,
        name: (firsts[c.firstName.trim().toLowerCase()] ?? 0) > 1
            ? '${c.firstName.trim()} ${c.lastName.trim()}'.trim()
            : c.firstName.trim(),
      ),
  ];
}
