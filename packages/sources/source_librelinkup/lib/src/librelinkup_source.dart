import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:steady_core/steady_core.dart';

import 'llu_api.dart';
import 'llu_diagnostics.dart';
import 'llu_mapping.dart';
import 'llu_models.dart';
import 'llu_session.dart';
import 'setup_texts.dart';

/// Glucose shared through a LibreLinkUp follower account.
///
/// The source signs in with the account's email and password, keeps them
/// with the session token in the [SecretStore] only, and signs in again on
/// its own when the token expires. `fetch` reads the cloud graph (about the
/// last 12 hours); `watch` polls the current value about once a minute
/// while someone listens, which the app does in the foreground.
///
/// Call [restore] once after creating it.
final class LibreLinkUpSource implements GlucoseSource, PersonChoiceSource {
  LibreLinkUpSource({
    http.Client? client,
    required this.clock,
    required this.store,
    LluApi? api,
    this.pollEvery = const Duration(minutes: 1),
    this.staleAfter = const Duration(minutes: 15),
    this.graphCacheFor = const Duration(seconds: 30),
    this.rateLimitPause = const Duration(minutes: 5),
    this.peopleCacheFor = const Duration(minutes: 5),
  }) : api = api ?? LluApi(client: client ?? http.Client());

  final LluApi api;
  final Clock clock;

  /// Holds the session, password included. Use a Keychain or Keystore
  /// implementation in the app.
  final SecretStore store;

  /// How often [watch] asks for the current value.
  final Duration pollEvery;

  /// With no reading newer than this, a fetch that reaches "now" marks the
  /// source stale.
  final Duration staleAfter;

  /// A graph younger than this is reused, so the sync and the live poll
  /// never ask twice in a row.
  final Duration graphCacheFor;

  /// After LibreLinkUp asks to slow down, nothing is requested for this
  /// long.
  final Duration rateLimitPause;

  /// [refreshPeople] asks the service at most this often.
  final Duration peopleCacheFor;

  /// How far back the cloud graph reaches.
  static const historyWindow = Duration(hours: 12);

  final _status = Latest<SourceStatus>(const SourceStatus.needsSetup());
  final _diagnostics = Latest<LluDiagnostics>(
    const LluDiagnostics(status: SourceStatus.needsSetup()),
  );
  late final _live = StreamController<List<GlucoseReading>>.broadcast(
    onListen: _startPolling,
    onCancel: _stopPolling,
  );

  LluSession? _session;
  ({DateTime at, LluGraph graph})? _cache;
  Future<LluGraph>? _inFlight;
  DateTime? _pausedUntil;
  DateTime? _lastEmitted;
  DateTime? _newest;
  DateTime? _peopleAt;
  Timer? _timer;

  @override
  SourceId get id => SourceId.libreLinkUp;

  /// The signed-in follower account, everyone it follows and whose
  /// glucose it shows; null while signed out. Never the password or token.
  @override
  SourceAccount? get account => switch (_session) {
    null => null,
    final s => SourceAccount(
      email: s.email,
      sharedBy: s.patientName,
      people: s.people,
      personId: s.patientId,
    ),
  };

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    live: true,
    historyDepth: historyWindow,
    needsLogin: true,
  );

  @override
  Stream<SourceStatus> get status => _status.stream;

  /// What the diagnostics screen shows; never credentials or tokens.
  Stream<LluDiagnostics> get diagnostics => _diagnostics.stream;

  LluDiagnostics get currentDiagnostics => _diagnostics.value;

  void _setStatus(SourceStatus next) {
    final current = _status.value;
    if (next == current) return;
    if (next.state == SourceState.stale &&
        current.state != SourceState.connected) {
      _status.value = const SourceStatus.connected();
    }
    _status.value = next;
    _diagnostics.value = _diagnostics.value.copyWith(status: next);
  }

  void _fail(SourceException e) {
    _diagnostics.value = _diagnostics.value.copyWith(lastError: () => '$e');
    _setStatus(SourceStatus.error(e.kind, detail: e.message));
  }

  /// Brings back an earlier sign-in from the store, without network.
  Future<void> restore() async {
    final session = await LluSession.read(store);
    _session = session;
    _diagnostics.value = _diagnostics.value.copyWith(
      region: () => session?.region,
    );
    _setStatus(
      session == null
          ? const SourceStatus.needsSetup()
          : const SourceStatus.connected(),
    );
  }

  @override
  SourceSetupFlow createSetupFlow() {
    String? email, password;
    String? region;
    LluStepRequired? step;

    Future<SetupStep> afterLogin(LluLogin login) async {
      switch (login) {
        case LluStepRequired():
          if (login.type != 'tou' && login.type != 'pp') {
            return LluTexts.unsupportedStep;
          }
          step = login;
          return LluTexts.acceptDocument(login.type);
        case LluRedirect():
          return LluTexts.unavailable('unexpected redirect');
        case LluLoggedIn(:final userId, :final ticket):
          step = null;
          final auth = LluAuth(
            region: region,
            token: ticket.token,
            userId: userId,
          );
          final people = await api.connections(auth);
          if (people.value.isEmpty) return LluTexts.noConnections;
          final shared = sharedPeople(people.value);
          final first = shared.first;
          final renewed = people.ticket ?? ticket;
          final session = LluSession(
            email: email!,
            password: password!,
            region: region,
            userId: userId,
            token: renewed.token,
            expires: renewed.expires,
            patientId: first.id,
            patientName: first.name,
            people: shared,
          );
          await session.write(store);
          _session = session;
          _cache = null;
          _pausedUntil = null;
          _peopleAt = clock();
          _diagnostics.value = _diagnostics.value.copyWith(
            region: () => region,
            lastError: () => null,
          );
          _setStatus(const SourceStatus.connected());
          var found = 0;
          try {
            final now = clock();
            found = (await fetch(
              now.subtract(historyWindow),
              now.add(const Duration(minutes: 1)),
            )).where((r) => r.kind == ReadingKind.history).length;
          } on SourceException {
            // Connected; the sync will try again.
          }
          email = password = null;
          return LluTexts.done(
            name: first.name,
            readings: found,
            following: people.value.length,
          );
      }
    }

    Future<SetupStep> signIn() async {
      final r = await api.login(email!, password!);
      region = r.region;
      return afterLogin(r.login);
    }

    Future<SetupStep> guarded(Future<SetupStep> Function() work) async {
      try {
        return await work();
      } on SourceException catch (e) {
        return switch (e.kind) {
          SourceErrorKind.authFailed => LluTexts.signIn(
            email: email,
            errorText: LluTexts.wrongPassword,
          ),
          SourceErrorKind.rateLimited => LluTexts.rateLimited,
          SourceErrorKind.network => LluTexts.network,
          _ => LluTexts.unavailable(e.message),
        };
      } on LluFormatException catch (e) {
        return LluTexts.unavailable('$e');
      } on LluTokenRejected {
        return LluTexts.signIn(email: email, errorText: LluTexts.wrongPassword);
      }
    }

    return HandlerSetupFlow(
      initial: LluTexts.signIn(),
      failureTitle: LluTexts.failureTitle,
      onCancel: () => email = password = null,
      onInput: (current, input, emit) async {
        switch (current) {
          case SetupCredentials():
            if (input is! SetupFieldsInput) return current;
            email = input.values[LluTexts.emailKey]?.trim();
            password = input.values[LluTexts.passwordKey];
            if ((email ?? '').isEmpty || (password ?? '').isEmpty) {
              return LluTexts.signIn(
                email: email,
                errorText: LluTexts.missingFields,
              );
            }
            emit(LluTexts.signingIn);
            return guarded(signIn);
          case SetupInfo():
            final pending = step;
            if (input is! SetupContinue || pending == null) return current;
            emit(LluTexts.signingIn);
            return guarded(
              () async => afterLogin(
                await api.acceptStep(
                  pending.type,
                  pending.token,
                  region: region,
                ),
              ),
            );
          case SetupFailed():
            if (input is! SetupRetry) return current;
            if (email == null || password == null) return LluTexts.signIn();
            emit(LluTexts.signingIn);
            return guarded(signIn);
          default:
            return current;
        }
      },
    );
  }

  @override
  Future<void> refreshPeople() async {
    final at = _peopleAt;
    if (_session == null ||
        (at != null && clock().difference(at) < peopleCacheFor)) {
      return;
    }
    final paused = _pausedUntil;
    if (paused != null && clock().isBefore(paused)) return;
    _peopleAt = clock();
    final List<LluConnection> found;
    try {
      found = await _authed(api.connections);
    } on SourceException catch (e) {
      if (e.kind == SourceErrorKind.rateLimited) {
        _pausedUntil ??= clock().add(rateLimitPause);
      }
      return;
    } on LluFormatException {
      return;
    }
    final session = _session;
    if (session == null || found.isEmpty) return;
    final people = sharedPeople(found);
    final current = people.where((p) => p.id == session.patientId);
    final next = session.copyWith(
      people: people,
      patientName: current.isEmpty ? null : current.first.name,
    );
    await next.write(store);
    _session = next;
  }

  @override
  Future<void> choosePerson(String personId) async {
    final session = _session;
    if (session == null) {
      throw StateError('LibreLinkUp is not connected');
    }
    final matches = session.people.where((p) => p.id == personId);
    if (matches.isEmpty) {
      throw ArgumentError.value(personId, 'personId', 'not followed');
    }
    if (personId == session.patientId) return;
    // A graph asked for the old person lands before the switch, never
    // after it.
    try {
      await _inFlight;
    } on Object {
      // The next fetch, for the new person, reports its own errors.
    }
    final person = matches.first;
    final next = (_session ?? session).copyWith(
      patientId: person.id,
      patientName: person.name,
    );
    await next.write(store);
    _session = next;
    _cache = null;
    _newest = null;
    _lastEmitted = null;
    _diagnostics.value = _diagnostics.value.copyWith(newestReading: () => null);
  }

  /// Runs [call] with the session, signing in again once when the token
  /// has expired or is refused, and keeps a renewed ticket.
  Future<T> _authed<T>(Future<LluResult<T>> Function(LluAuth auth) call) async {
    var session = _session;
    if (session == null) {
      throw const SourceException(
        SourceErrorKind.unavailable,
        'LibreLinkUp is not connected',
      );
    }
    if (!session.expires.isAfter(clock().add(const Duration(minutes: 1)))) {
      session = await _signInAgain(session);
    }
    LluResult<T> result;
    try {
      result = await call(session.auth);
    } on LluTokenRejected {
      session = await _signInAgain(session);
      try {
        result = await call(session.auth);
      } on LluTokenRejected {
        throw const SourceException(
          SourceErrorKind.authFailed,
          'LibreLinkUp refused the new session',
        );
      }
    }
    final ticket = result.ticket;
    if (ticket != null && ticket.token != session.token) {
      session = session.copyWith(token: ticket.token, expires: ticket.expires);
      await session.write(store);
      _session = session;
    }
    return result.value;
  }

  Future<LluSession> _signInAgain(LluSession session) async {
    final r = await api.login(
      session.email,
      session.password,
      region: session.region,
    );
    final login = r.login;
    if (login is! LluLoggedIn) {
      throw const SourceException(
        SourceErrorKind.authFailed,
        'LibreLinkUp asks this account to accept new terms; sign in again '
        'in Settings',
      );
    }
    final next = session.copyWith(
      region: r.region,
      userId: login.userId,
      token: login.ticket.token,
      expires: login.ticket.expires,
    );
    await next.write(store);
    _session = next;
    return next;
  }

  /// The graph, from the short cache or the service. Concurrent callers
  /// share one request.
  Future<LluGraph> _graph() async {
    final now = clock();
    final cached = _cache;
    if (cached != null && now.difference(cached.at) < graphCacheFor) {
      return cached.graph;
    }
    final paused = _pausedUntil;
    if (paused != null && now.isBefore(paused)) {
      throw const SourceException(
        SourceErrorKind.rateLimited,
        'Waiting before asking LibreLinkUp again',
      );
    }
    return _inFlight ??= () async {
      try {
        final session = _session;
        if (session == null) {
          throw const SourceException(
            SourceErrorKind.unavailable,
            'LibreLinkUp is not connected',
          );
        }
        final graph = await _authed(
          (auth) => api.graph(auth, session.patientId),
        );
        _cache = (at: clock(), graph: graph);
        return graph;
      } on LluFormatException catch (e) {
        throw SourceException(SourceErrorKind.unavailable, '$e');
      } on SourceException catch (e) {
        if (e.kind == SourceErrorKind.rateLimited) {
          _pausedUntil ??= clock().add(rateLimitPause);
        }
        rethrow;
      } finally {
        _inFlight = null;
      }
    }();
  }

  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) async {
    if (_session == null) {
      throw const SourceException(
        SourceErrorKind.unavailable,
        'LibreLinkUp is not connected',
      );
    }
    if (!from.isBefore(to)) return const [];
    final LluGraph graph;
    try {
      graph = await _graph();
    } on SourceException catch (e) {
      _fail(e);
      rethrow;
    }
    final readings = mapGraph(graph, from: from, to: to);
    _noteGraph(graph);
    _setStatus(_freshness(to));
    return readings;
  }

  void _noteGraph(LluGraph graph) {
    DateTime? newest;
    for (final m in [...graph.points, ?graph.current]) {
      if (newest == null || m.time.isAfter(newest)) newest = m.time;
    }
    if (newest != null && (_newest == null || newest.isAfter(_newest!))) {
      _newest = newest;
    }
    _diagnostics.value = _diagnostics.value.copyWith(
      lastFetchAt: () => clock().toUtc(),
      graphPoints: () => graph.points.length,
      newestReading: () => _newest,
      lastError: () => null,
    );
  }

  SourceStatus _freshness(DateTime to) {
    final now = clock();
    final reachesNow = !to.isBefore(now.subtract(staleAfter));
    if (!reachesNow) {
      return _status.value.state == SourceState.stale
          ? const SourceStatus.stale()
          : const SourceStatus.connected();
    }
    final newest = _newest;
    final fresh = newest != null && now.difference(newest) <= staleAfter;
    return fresh ? const SourceStatus.connected() : const SourceStatus.stale();
  }

  @override
  Stream<List<GlucoseReading>> watch() => _live.stream;

  /// Asks for the current value once and delivers what is new to [watch]
  /// listeners. Failures only change the status; the next poll tries
  /// again. The timer calls this; tests call it directly.
  Future<void> poll() async {
    if (_session == null) return;
    final now = clock();
    final List<GlucoseReading> readings;
    try {
      readings = await fetch(
        _lastEmitted ?? now.subtract(staleAfter),
        now.add(const Duration(minutes: 1)),
      );
    } on SourceException {
      return;
    }
    final fresh = [
      for (final r in readings)
        if (_lastEmitted == null || r.time.isAfter(_lastEmitted!)) r,
    ];
    if (fresh.isEmpty) return;
    _lastEmitted = fresh.last.time;
    if (!_live.isClosed) _live.add(fresh);
  }

  void _startPolling() {
    _timer ??= Timer.periodic(pollEvery, (_) => unawaited(poll()));
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  /// Forgets the account: email, password and token leave the store.
  @override
  Future<void> disconnect() async {
    await store.delete(LluSession.storeKey);
    _session = null;
    _cache = null;
    _newest = null;
    _lastEmitted = null;
    _pausedUntil = null;
    _peopleAt = null;
    _diagnostics.value = _diagnostics.value.copyWith(
      region: () => null,
      newestReading: () => null,
    );
    _setStatus(const SourceStatus.needsSetup());
  }

  /// Stops polling and closes the streams.
  Future<void> dispose() async {
    _stopPolling();
    await _live.close();
    await _status.close();
    await _diagnostics.close();
  }
}
