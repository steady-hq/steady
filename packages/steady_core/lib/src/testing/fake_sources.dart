import 'dart:async';

import '../model/activity_sample.dart';
import '../model/glucose_reading.dart';
import '../model/source_id.dart';
import '../model/workout.dart';
import '../ports/activity_source.dart';
import '../ports/glucose_export_target.dart';
import '../ports/glucose_source.dart';
import '../ports/setup_flow.dart';
import '../ports/sleep_source.dart';
import '../ports/steps_source.dart';
import '../ports/workout_source.dart';
import '../util/latest.dart';

/// A scriptable [GlucoseSource] for unit, widget and e2e tests.
///
/// Give it readings with [add], push live batches with [emitLive], and
/// drive its status with [setStatus]. [fetchError] makes the next fetches
/// throw.
final class FakeGlucoseSource implements GlucoseSource {
  FakeGlucoseSource({
    this.id = const SourceId('fake'),
    this.capabilities = const SourceCapabilities(live: true),
    Iterable<GlucoseReading> readings = const [],
    SourceStatus status = const SourceStatus.connected(),
  }) : _status = Latest(status) {
    add(readings);
  }

  @override
  final SourceId id;

  @override
  final SourceCapabilities capabilities;

  final Latest<SourceStatus> _status;
  final _live = StreamController<List<GlucoseReading>>.broadcast();
  final _readings = <(ReadingKind, int), GlucoseReading>{};

  /// When set, [fetch] throws it.
  SourceException? fetchError;

  /// Every window [fetch] was called with, in order.
  final fetchCalls = <(DateTime, DateTime)>[];
  int disconnectCalls = 0;

  SourceStatus get currentStatus => _status.value;

  void setStatus(SourceStatus status) => _status.value = status;

  /// Adds readings that later fetches return. Their source is set to [id].
  void add(Iterable<GlucoseReading> readings) {
    for (final r in readings) {
      final own = r.source == id ? r : r.copyWith(source: id);
      _readings[(own.kind, own.time.millisecondsSinceEpoch)] = own;
    }
  }

  /// Adds [batch] and delivers it to [watch] listeners.
  void emitLive(List<GlucoseReading> batch) {
    final own = [
      for (final r in batch) r.source == id ? r : r.copyWith(source: id),
    ]..sort((a, b) => a.time.compareTo(b.time));
    add(own);
    _live.add(own);
  }

  @override
  Stream<SourceStatus> get status => _status.stream;

  @override
  SourceSetupFlow createSetupFlow() => HandlerSetupFlow(
    initial: const SetupInfo(title: 'Connect the fake source'),
    onInput: (current, input, emit) {
      setStatus(const SourceStatus.connected());
      return const SetupDone(title: 'Connected');
    },
  );

  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) async {
    fetchCalls.add((from, to));
    final error = fetchError;
    if (error != null) throw error;
    if (_status.value.state == SourceState.needsSetup) {
      throw const SourceException(
        SourceErrorKind.unavailable,
        'The source is not set up',
      );
    }
    final out = [
      for (final r in _readings.values)
        if (!r.time.isBefore(from) && r.time.isBefore(to)) r,
    ];
    out.sort((a, b) {
      final c = a.time.compareTo(b.time);
      return c != 0 ? c : a.kind.index.compareTo(b.kind.index);
    });
    return out;
  }

  @override
  Stream<List<GlucoseReading>> watch() =>
      capabilities.live ? _live.stream : const Stream.empty();

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    setStatus(const SourceStatus.needsSetup());
  }
}

/// A [GlucoseSource] signed in to an account that follows several
/// people, like LibreLinkUp: each person's readings come from their own
/// [FakeGlucoseSource] in [byPerson], and [choosePerson] switches which
/// one it reads.
final class FakePeopleSource implements GlucoseSource, PersonChoiceSource {
  FakePeopleSource({
    this.id = SourceId.libreLinkUp,
    this.email = 'follower@example.com',
    required this.people,
    required this.byPerson,
    String? personId,
  }) : _personId = personId ?? people.first.id;

  @override
  final SourceId id;
  final String email;

  /// Everyone the account follows; [refreshPeople] keeps it.
  List<SharedPerson> people;

  /// Each person's readings, by person id; their ids are set to [id].
  final Map<String, FakeGlucoseSource> byPerson;
  final _status = Latest<SourceStatus>(const SourceStatus.connected());
  final _live = StreamController<List<GlucoseReading>>.broadcast();
  String _personId;
  int refreshCalls = 0;

  FakeGlucoseSource get _current => byPerson[_personId]!;

  @override
  SourceCapabilities get capabilities =>
      const SourceCapabilities(live: true, needsLogin: true);

  @override
  SourceAccount? get account => SourceAccount(
    email: email,
    sharedBy: people.firstWhere((p) => p.id == _personId).name,
    people: people,
    personId: _personId,
  );

  @override
  Stream<SourceStatus> get status => _status.stream;

  @override
  Future<void> refreshPeople() async => refreshCalls++;

  @override
  Future<void> choosePerson(String personId) async {
    if (!people.any((p) => p.id == personId)) {
      throw ArgumentError.value(personId, 'personId', 'not followed');
    }
    _personId = personId;
  }

  /// Delivers [batch] as the live value of the person shown.
  void emitLive(List<GlucoseReading> batch) => _live.add([
    for (final r in batch) r.source == id ? r : r.copyWith(source: id),
  ]);

  @override
  SourceSetupFlow createSetupFlow() => _current.createSetupFlow();

  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) async => [
    for (final r in await _current.fetch(from, to))
      r.source == id ? r : r.copyWith(source: id),
  ];

  @override
  Stream<List<GlucoseReading>> watch() => _live.stream;

  @override
  Future<void> disconnect() async =>
      _status.value = const SourceStatus.needsSetup();
}

/// An [ActivitySource] that returns the samples it was given.
final class FakeActivitySource implements ActivitySource {
  FakeActivitySource({
    this.id = const SourceId('fake'),
    Iterable<ActivitySample> samples = const [],
  }) : samples = samples.toList();

  @override
  final SourceId id;

  final List<ActivitySample> samples;

  @override
  Future<List<ActivitySample>> fetch(DateTime from, DateTime to) async {
    final out = [
      for (final s in samples)
        if (!s.start.isBefore(from) && s.start.isBefore(to)) s,
    ]..sort((a, b) => a.start.compareTo(b.start));
    return out;
  }
}

/// A [WorkoutSource] that returns the workouts it was given.
final class FakeWorkoutSource implements WorkoutSource {
  FakeWorkoutSource({
    this.name = 'Apple Health',
    this.grant = true,
    Iterable<ImportedWorkout> stored = const [],
  }) : stored = stored.toList();

  @override
  final String name;

  /// What the permission sheet answers.
  bool grant;

  /// When set, reads throw it.
  Object? failure;

  /// The workouts in the store.
  final List<ImportedWorkout> stored;

  /// How many times access was asked for.
  int accessRequests = 0;

  /// Every window read, oldest call first.
  final List<(DateTime, DateTime)> reads = [];

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    return grant;
  }

  @override
  Future<List<ImportedWorkout>> workouts(DateTime from, DateTime to) async {
    if (failure != null) throw failure!;
    reads.add((from, to));
    return [
      for (final w in stored)
        if (!w.start.isBefore(from) && w.start.isBefore(to)) w,
    ];
  }
}

/// A [SleepSource] that returns the sleep blocks it was given.
final class FakeSleepSource implements SleepSource {
  FakeSleepSource({
    this.name = 'Apple Health',
    this.grant = true,
    Iterable<ActivitySample> stored = const [],
  }) : stored = stored.toList();

  @override
  final String name;

  /// What the permission sheet answers.
  bool grant;

  /// When set, reads throw it.
  Object? failure;

  /// The sleep in the store.
  final List<ActivitySample> stored;

  /// How many times access was asked for.
  int accessRequests = 0;

  /// Every window read, oldest call first.
  final List<(DateTime, DateTime)> reads = [];

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    return grant;
  }

  @override
  Future<List<ActivitySample>> sleep(DateTime from, DateTime to) async {
    if (failure != null) throw failure!;
    reads.add((from, to));
    return [
      for (final s in stored)
        if (!s.start.isBefore(from) && s.start.isBefore(to)) s,
    ];
  }
}

/// A [StepsSource] that returns the step samples it was given.
final class FakeStepsSource implements StepsSource {
  FakeStepsSource({
    this.name = 'Apple Health',
    this.grant = true,
    Iterable<ActivitySample> stored = const [],
  }) : stored = stored.toList();

  @override
  final String name;

  /// What the permission sheet answers.
  bool grant;

  /// When set, reads throw it.
  Object? failure;

  /// The steps in the store; tests may change them between reads.
  final List<ActivitySample> stored;

  /// How many times access was asked for.
  int accessRequests = 0;

  /// Every window read, oldest call first.
  final List<(DateTime, DateTime)> reads = [];

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    return grant;
  }

  @override
  Future<List<ActivitySample>> steps(DateTime from, DateTime to) async {
    if (failure != null) throw failure!;
    reads.add((from, to));
    return [
      for (final s in stored)
        if (!s.start.isBefore(from) && s.start.isBefore(to)) s,
    ];
  }
}

/// A [GlucoseExportTarget] that keeps what is saved in memory.
final class FakeGlucoseExportTarget implements GlucoseExportTarget {
  FakeGlucoseExportTarget({
    this.name = 'Apple Health',
    this.grant = true,
    Iterable<DateTime> others = const [],
  }) : others = others.toList();

  @override
  final String name;

  /// What the permission sheet answers.
  bool grant;

  /// Times of samples other apps saved; tests may change them.
  final List<DateTime> others;

  /// Every reading saved, in the order saved.
  final List<GlucoseReading> saved = [];

  /// Each write call's readings.
  final List<List<GlucoseReading>> writes = [];

  /// When set, writes throw it.
  Object? writeFailure;

  /// When set, writes throw [writeFailure] only from this write on
  /// (0 is the first), so earlier pieces land.
  int failFromWrite = 0;

  /// How many times access was asked for.
  int accessRequests = 0;

  /// What [canWrite] answers.
  bool? writeAllowed = true;

  @override
  Future<bool?> canWrite() async => writeAllowed;

  @override
  Future<bool> requestAccess() async {
    accessRequests++;
    return grant;
  }

  @override
  Future<List<DateTime>> othersSamples(DateTime from, DateTime to) async => [
    for (final t in others)
      if (!t.isBefore(from) && !t.isAfter(to)) t,
  ];

  @override
  Future<void> write(List<GlucoseReading> readings) async {
    final failure = writeFailure;
    if (failure != null && writes.length >= failFromWrite) throw failure;
    writes.add(List.unmodifiable(readings));
    saved.addAll(readings);
  }
}

/// A [FakeGlucoseSource] that can say where its history begins.
final class FakeHistorySource implements GlucoseHistorySource {
  FakeHistorySource(Iterable<GlucoseReading> readings)
    : inner = FakeGlucoseSource(id: SourceId.health, readings: readings) {
    all.addAll(readings);
  }

  final FakeGlucoseSource inner;

  /// Every reading it holds.
  final all = <GlucoseReading>[];

  /// How often [oldestTime] was asked.
  var oldestAsked = 0;

  /// Called at the start of each fetch, with how many came before.
  void Function(int n)? onFetch;

  void add(Iterable<GlucoseReading> readings) {
    all.addAll(readings);
    inner.add(readings);
  }

  @override
  Future<DateTime?> oldestTime() async {
    oldestAsked++;
    DateTime? t;
    for (final r in all) {
      if (t == null || r.time.isBefore(t)) t = r.time;
    }
    return t;
  }

  @override
  Future<List<GlucoseReading>> fetch(DateTime from, DateTime to) {
    onFetch?.call(inner.fetchCalls.length);
    return inner.fetch(from, to);
  }

  @override
  SourceId get id => inner.id;
  @override
  SourceCapabilities get capabilities => inner.capabilities;
  @override
  Stream<SourceStatus> get status => inner.status;
  @override
  SourceSetupFlow createSetupFlow() => inner.createSetupFlow();
  @override
  Stream<List<GlucoseReading>> watch() => inner.watch();
  @override
  Future<void> disconnect() => inner.disconnect();
}
