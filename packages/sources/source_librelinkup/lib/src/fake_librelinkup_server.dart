import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:steady_core/steady_core.dart';

/// A request the fake server received. Headers are kept so tests can check
/// what was sent; nothing here is ever logged.
typedef FakeLluRequest = ({
  String method,
  String host,
  String path,
  Map<String, String> headers,
  String body,
});

/// An in-memory LibreLinkUp service with the response shapes of the real
/// one, for tests and headless e2e runs. Point a source at [client].
///
/// The account lives in [region]; a sign-in on the global host is
/// redirected there, as the real service does. Glucose comes from
/// [valueAt] (or the person's entry in [valuesFor]) every five minutes for the last 12 hours before the clock,
/// plus a current value at the clock's minute.
final class FakeLibreLinkUpServer {
  FakeLibreLinkUpServer({
    required this.clock,
    this.email = 'follower@example.com',
    this.password = 'correct horse',
    this.region = 'eu',
    List<String> pendingSteps = const [],
    List<({String id, String firstName})>? connections,
    double Function(int minutesAgo)? valueAt,
    this.valuesFor = const {},
    this.lastNames = const {},
    this.tokenLifetime = const Duration(days: 180),
  }) : pendingSteps = [...pendingSteps],
       connections = connections ?? [(id: 'patient-1', firstName: 'Alex')],
       valueAt = valueAt ?? _defaultValue;

  final Clock clock;
  final String email;
  final String password;

  /// Null for an account on the global host.
  final String? region;

  /// Documents still to accept at the next sign-in, in order (`tou`, `pp`).
  final List<String> pendingSteps;
  final List<({String id, String firstName})> connections;
  final double Function(int minutesAgo) valueAt;

  /// Glucose per followed person (by id), for accounts that follow
  /// several; anyone missing gets [valueAt].
  final Map<String, double Function(int minutesAgo)> valuesFor;

  /// Last names by person id; anyone missing is "Sample".
  final Map<String, String> lastNames;
  final Duration tokenLifetime;

  static const userId = 'user-7f3a';

  /// The next requests answer with HTTP 429.
  int rateLimitNext = 0;

  /// The next sign-ins answer as a lockout after failed attempts.
  bool lockedOut = false;

  /// The next data requests answer with this HTTP status, then normal.
  int? failNextWith;

  /// The graph comes back in an unexpected shape.
  bool driftGraphSchema = false;

  /// Requests fail as if the phone were offline.
  bool offline = false;

  final requests = <FakeLluRequest>[];
  final _valid = <String>{};
  final _stepTokens = <String>{};
  int _issued = 0;

  int get logins => requests.where((r) => r.path == '/llu/auth/login').length;

  /// Makes every token issued so far stop working, as after expiry.
  void expireTokens() => _valid.clear();

  late final http.Client client = MockClient(_handle);

  static double _defaultValue(int minutesAgo) =>
      110 + 30 * ((minutesAgo ~/ 5) % 24 - 12).abs() / 12;

  String get _host => switch (region) {
    null => 'api.libreview.io',
    'ru' => 'api.libreview.ru',
    final r => 'api-$r.libreview.io',
  };

  Future<http.Response> _handle(http.Request request) async {
    requests.add((
      method: request.method,
      host: request.url.host,
      path: request.url.path,
      headers: Map.of(request.headers),
      body: request.body,
    ));
    if (offline) throw http.ClientException('offline', request.url);
    if (rateLimitNext > 0) {
      rateLimitNext--;
      return _json({'status': 429}, code: 429);
    }
    final path = request.url.path;
    if (path == '/llu/auth/login') return _login(request);
    if (path.startsWith('/auth/continue/')) return _continue(request);

    if (request.url.host != _host) return _json({'status': 2}, code: 401);
    final token = _bearer(request);
    if (token == null || !_valid.contains(token)) {
      return _json({
        'status': 2,
        'error': {'message': 'notAuthenticated'},
      }, code: 401);
    }
    final fail = failNextWith;
    if (fail != null) {
      failNextWith = null;
      return _json({'status': fail}, code: fail);
    }
    if (path == '/llu/connections') {
      return _json({
        'status': 0,
        'data': [
          for (final c in connections)
            {
              'patientId': c.id,
              'firstName': c.firstName,
              'lastName': lastNames[c.id] ?? 'Sample',
              'targetLow': 70,
              'targetHigh': 180,
              'glucoseMeasurement': _measurement(
                _minute(),
                c.id,
                current: true,
              ),
            },
        ],
        'ticket': _ticket(_rotate(token)),
      });
    }
    final graph = RegExp(r'^/llu/connections/([^/]+)/graph$').firstMatch(path);
    if (graph != null) {
      final id = Uri.decodeComponent(graph.group(1)!);
      if (!connections.any((c) => c.id == id)) {
        return _json({'status': 1}, code: 404);
      }
      if (driftGraphSchema) {
        return _json({
          'status': 0,
          'data': {'readings': []},
        });
      }
      return _json({
        'status': 0,
        'data': {
          'connection': {
            'patientId': id,
            'glucoseMeasurement': _measurement(_minute(), id, current: true),
          },
          'activeSensors': [],
          'graphData': [for (final t in _historyTimes()) _measurement(t, id)],
        },
        'ticket': _ticket(_rotate(token)),
      });
    }
    return _json({'status': 1}, code: 404);
  }

  http.Response _login(http.Request request) {
    final body = (jsonDecode(request.body) as Map).cast<String, Object?>();
    if (lockedOut) {
      return _json({
        'status': 429,
        'data': {
          'code': 60,
          'data': {'failures': 3, 'interval': 60, 'lockout': 300},
        },
      });
    }
    if (body['email'] != email || body['password'] != password) {
      return _json({
        'status': 2,
        'error': {'message': 'Bad credentials'},
      });
    }
    if (request.url.host != _host) {
      return _json({
        'status': 0,
        'data': {'redirect': true, 'region': region},
      });
    }
    if (pendingSteps.isNotEmpty) return _step(pendingSteps.first);
    return _loggedIn();
  }

  http.Response _continue(http.Request request) {
    final token = _bearer(request);
    final type = request.url.path.split('/').last;
    if (token == null || !_stepTokens.remove(token)) {
      return _json({'status': 2}, code: 401);
    }
    if (pendingSteps.isEmpty || pendingSteps.first != type) {
      return _json({'status': 1}, code: 400);
    }
    pendingSteps.removeAt(0);
    if (pendingSteps.isNotEmpty) return _step(pendingSteps.first);
    return _loggedIn();
  }

  http.Response _step(String type) {
    final token = 'step-${++_issued}';
    _stepTokens.add(token);
    return _json({
      'status': 4,
      'data': {
        'step': {
          'type': type,
          'componentName': 'AcceptDocument',
          'props': {'reaccept': true, 'type': type},
        },
        'user': {'id': userId, 'country': 'DE'},
        'authTicket': _ticket(token, lifetime: const Duration(minutes: 5)),
      },
    });
  }

  http.Response _loggedIn() {
    final token = 'token-${++_issued}';
    _valid.add(token);
    return _json({
      'status': 0,
      'data': {
        'user': {'id': userId, 'country': 'DE', 'uiLanguage': 'en-US'},
        'authTicket': _ticket(token),
      },
    });
  }

  /// Data responses hand out a new token in their ticket, as the real
  /// service sometimes does. The old one keeps working.
  bool rotateTokens = false;

  String _rotate(String token) {
    if (!rotateTokens) return token;
    final next = 'token-${++_issued}';
    _valid.add(next);
    return next;
  }

  Map<String, Object?> _ticket(String token, {Duration? lifetime}) => {
    'token': token,
    'expires':
        clock().toUtc().add(lifetime ?? tokenLifetime).millisecondsSinceEpoch ~/
        1000,
    'duration': (lifetime ?? tokenLifetime).inMilliseconds,
  };

  /// The clock's time, to the minute.
  DateTime _minute() {
    final now = clock().toUtc();
    return DateTime.utc(now.year, now.month, now.day, now.hour, now.minute);
  }

  /// Every five-minute mark of the last 12 hours, oldest first.
  Iterable<DateTime> _historyTimes() sync* {
    final now = _minute();
    final mark = now.subtract(Duration(minutes: now.minute % 5));
    for (var k = 143; k >= 0; k--) {
      yield mark.subtract(Duration(minutes: 5 * k));
    }
  }

  Map<String, Object?> _measurement(
    DateTime t,
    String patientId, {
    bool current = false,
  }) {
    final minutesAgo = _minute().difference(t).inMinutes;
    final value = (valuesFor[patientId] ?? valueAt)(minutesAgo);
    return {
      'FactoryTimestamp': formatFactoryTimestamp(t),
      'Timestamp': formatFactoryTimestamp(t.add(const Duration(hours: 1))),
      'type': current ? 1 : 0,
      'ValueInMgPerDl': value.round(),
      'Value': value.round(),
      'GlucoseUnits': 1,
      'MeasurementColor': 1,
      'isHigh': false,
      'isLow': false,
      if (current) 'TrendArrow': 3,
      if (current) 'TrendMessage': null,
    };
  }

  static String? _bearer(http.Request request) {
    final h = request.headers['authorization'];
    if (h == null || !h.startsWith('Bearer ')) return null;
    return h.substring(7);
  }

  static http.Response _json(Map<String, Object?> body, {int code = 200}) =>
      http.Response(
        jsonEncode(body),
        code,
        headers: {'content-type': 'application/json'},
      );
}

/// Formats a UTC time the way LibreLinkUp writes `FactoryTimestamp`.
String formatFactoryTimestamp(DateTime t) {
  final u = t.toUtc();
  final h12 = u.hour % 12 == 0 ? 12 : u.hour % 12;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.month}/${u.day}/${u.year} $h12:${two(u.minute)}:'
      '${two(u.second)} ${u.hour < 12 ? 'AM' : 'PM'}';
}
