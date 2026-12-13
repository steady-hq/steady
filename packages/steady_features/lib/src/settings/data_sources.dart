import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/formats.dart';
import '../copy/shell_copy.dart';
import '../sources/sources_cubit.dart';
import '../today/today_copy.dart';
import 'health_arrivals.dart';
import 'workout_import_cubit.dart';

/// Texts for Settings > Glucose source and From Apple Health, the
/// glucose source page and the Insights footnote. [store] is the health
/// store's name: "Apple Health" or "Health Connect".
abstract final class DataSourcesCopy {
  static const glucoseHeader = 'Glucose source';
  static const glucose = 'Glucose';
  static const notConnected = 'Not connected';
  static const off = 'Off';
  static const connected = 'Connected';
  static const signedOut = 'Signed out';
  static const signInAgain = 'Sign in again';
  static const noneYet = 'None yet';

  /// "older from Apple Health", after the source's name.
  static String olderFrom(String store) => 'older from $store';

  /// Under the glucose group: where readings are kept and where older
  /// ones come from.
  static String keepsAYear(String? store) => store == null
      ? 'Steady keeps a year of readings on this phone.'
      : 'Steady keeps a year of readings on this phone. Older readings, '
            'and any gaps, come from $store.';

  static String fromHeader(String store) => 'From $store';
  static const sleep = 'Sleep';
  static const workouts = 'Workouts';
  static const steps = 'Steps';

  /// The action that asks for access the first time and opens the
  /// system settings after that.
  static String choose(String store) => 'Choose in $store';

  static String healthFooter(String store, {required bool anyMissing}) =>
      'Shown next to your glucose on Home and in Insights. $store decides '
      'what Steady may read; you choose there.'
      '${anyMissing ? ' If you expected data here, check that it’s allowed in $store.' : ''}';

  // The glucose source page.

  /// "Use LibreLinkUp": the switch that turns the primary off and on.
  static String use(String name) => 'Use $name';
  static const account = 'Account';
  static const sharedBy = 'Shared by';
  static const status = 'Status';

  /// A followed person in the "Shared by" choice; the service may give
  /// no name.
  static String person(String name) => name.isEmpty ? 'No name given' : name;

  /// Under the "Shared by" choice, for an account that follows several.
  static String peopleFooter(int count) =>
      'This account follows $count people. Steady shows one at a time.';

  /// The sheet before showing someone else's glucose.
  static String choosePersonMessage({
    required String source,
    required String from,
    required String to,
    String? savingTo,
  }) {
    final fromWhose = from.isEmpty ? 'the current' : '$from’s';
    final toWhose = to.isEmpty ? 'the new person’s' : '$to’s';
    final saving = savingTo == null
        ? ''
        : ' Saving to $savingTo turns off, so $toWhose readings aren’t '
              'saved next to ${from.isEmpty ? 'the current ones' : '$from’s'}. '
              'You can turn it on again in Settings.';
    return 'Steady removes $fromWhose $source readings from this phone and '
        'brings in $toWhose last 12 hours.$saving';
  }

  static String choosePersonAction(String name) =>
      name.isEmpty ? 'Show This Person' : 'Show $name';

  /// "Updated 2 min ago": the status of a source that is reading.
  static String updated(String ago) => 'Updated $ago';
  static const signInAgainRow = 'Sign In Again';

  static String useFooter({required bool signsIn}) => signsIn
      ? 'Turning this off stops new readings and keeps you signed in.'
      : 'Turning this off stops new readings.';

  static const otherSources = 'Other sources';
  static const oneAtATime =
      'One source at a time. Switching keeps your readings.';

  /// A row that sets up a source when there is no primary.
  static String connect(String name) => 'Connect $name';

  static const fillsGaps = 'Fills gaps';
  static const inUse = 'In use';

  /// Under Apple Health with no primary: it is all there is for now.
  static String healthOnlyFooter(String store) =>
      'With no source above, glucose comes from $store. Once one is '
      'connected, $store fills gaps and older history.';
  static String fillsGapsFooter(String store) =>
      '$store readings fill gaps and older history. Where both have a '
      'reading, the source above is used.';

  static String signOut(String name) => 'Sign Out of $name';
  static const signOutAction = 'Sign Out';
  static String signOutMessage(String name) =>
      'Steady forgets this $name account and stops reading from it. '
      'Readings already on this phone stay.';

  /// Under "Save to Apple Health" when a source has just connected.
  static const saveSubtitle = 'So other apps can use these readings';

  // The Insights footnote.
  static const whereHeader = 'Where this comes from';
  static const link = 'Data sources';
  static const workedOut =
      'Worked out on this phone from the readings Steady keeps here.';

  /// "Older from Apple Health", under Glucose in the Insights footnote.
  static String olderFromLine(String store) => 'Older from $store';
}

/// What the Glucose row in Settings shows: the source and how it is, and
/// the state its dot is drawn in.
@immutable
final class GlucoseLine {
  const GlucoseLine(this.subtitle, this.state);

  /// "LibreLinkUp · 2 min ago", "LibreLinkUp · Off", "Not connected".
  final String subtitle;
  final SourceState state;

  @override
  bool operator ==(Object other) =>
      other is GlucoseLine &&
      other.subtitle == subtitle &&
      other.state == state;

  @override
  int get hashCode => Object.hash(subtitle, state);

  @override
  String toString() => 'GlucoseLine($subtitle, ${state.name})';
}

/// True when the primary needs the person to sign in again: its sign-in
/// is gone or no longer accepted.
bool isSignedOut(SourceRowState row) =>
    row.state == SourceState.needsSetup ||
    row.status.error == SourceErrorKind.authFailed;

/// How the primary is, without its name: "2 min ago", "Off", "Signed
/// out", "Connecting", "No connection". [newest] is the time of its
/// newest stored reading.
GlucoseLine primaryDetail({
  required SourceRowState row,
  required bool on,
  required DateTime now,
  DateTime? newest,
}) {
  if (!on) {
    return const GlucoseLine(DataSourcesCopy.off, SourceState.needsSetup);
  }
  if (isSignedOut(row)) {
    return const GlucoseLine(DataSourcesCopy.signedOut, SourceState.error);
  }
  return switch (row.state) {
    SourceState.connecting => GlucoseLine(
      ShellCopy.sourceState(row.status),
      SourceState.connecting,
    ),
    SourceState.error => GlucoseLine(
      ShellCopy.sourceState(row.status),
      SourceState.error,
    ),
    final s => GlucoseLine(
      newest == null ? DataSourcesCopy.connected : formatAgo(newest, now),
      s,
    ),
  };
}

/// The Glucose row in Settings, by state: the primary with how it is
/// (and "older from Apple Health" once the store brought older history),
/// the health store's glucose when there is no primary, or "Not
/// connected". [newestPrimary] is the primary's newest stored reading.
GlucoseLine glucoseLine({
  required SourcesState sources,
  required HealthArrivals arrivals,
  required DateTime now,
  DateTime? newestPrimary,
  String? store,
}) {
  final row = sources.primaryRow;
  if (row != null) {
    final d = primaryDetail(
      row: row,
      on: sources.primaryOn,
      now: now,
      newest: newestPrimary,
    );
    final detail = isSignedOut(row) && sources.primaryOn
        ? '${d.subtitle} · ${DataSourcesCopy.signInAgain}'
        : d.subtitle;
    final older =
        sources.primaryOn &&
        arrivals.olderFromHealth &&
        store != null &&
        (d.state == SourceState.connected || d.state == SourceState.stale);
    return GlucoseLine(
      '${row.name} · $detail${older ? ' · ${DataSourcesCopy.olderFrom(store)}' : ''}',
      d.state,
    );
  }
  final health = sources.secondaryRow;
  if (health != null && health.state != SourceState.needsSetup) {
    final newest = arrivals.newestGlucose;
    final GlucoseLine d = switch (health.state) {
      SourceState.error || SourceState.connecting => GlucoseLine(
        ShellCopy.sourceState(health.status),
        health.state,
      ),
      final s => GlucoseLine(
        newest == null ? DataSourcesCopy.noneYet : formatAgo(newest, now),
        s,
      ),
    };
    return GlucoseLine('${health.name} · ${d.subtitle}', d.state);
  }
  return const GlucoseLine(
    DataSourcesCopy.notConnected,
    SourceState.needsSetup,
  );
}

/// One row of From Apple Health: what it is and what arrived.
typedef HealthRow = ({String key, String title, String value});

/// The four rows of From Apple Health, each with what arrived or "None
/// yet"; values stay empty until the stores have answered.
List<HealthRow> healthRows(
  HealthArrivals a, {
  required DateTime now,
  required Formats formats,
}) {
  String value(Object? got, String Function() text) => !a.loaded
      ? ''
      : got == null
      ? DataSourcesCopy.noneYet
      : text();
  final today = startOfDay(now.toLocal());
  // Whole local days back; rounded, as a day across a clock change is 23
  // or 25 hours.
  int daysAgo(DateTime t) =>
      (today.difference(startOfDay(t.toLocal())).inHours / 24).round();
  String day(DateTime t) => switch (daysAgo(t)) {
    <= 0 => 'Today',
    1 => 'Yesterday',
    _ => formats.dayMonth(t),
  };
  return [
    (
      key: 'glucose',
      title: DataSourcesCopy.glucose,
      value: value(a.newestGlucose, () {
        final t = a.newestGlucose!;
        return daysAgo(t) <= 1
            ? '${day(t)}, ${formats.time(t)}'
            : 'Up to ${formats.date(t)}';
      }),
    ),
    (
      key: 'sleep',
      title: DataSourcesCopy.sleep,
      value: value(a.lastSleep, () {
        final s = a.lastSleep!;
        final when = daysAgo(s.end) <= 0
            ? 'Last night'
            : formats.dayMonth(s.end);
        return '$when, ${hoursMinutes(s.asleep)}';
      }),
    ),
    (
      key: 'workouts',
      title: DataSourcesCopy.workouts,
      value: value(a.lastWorkout, () => day(a.lastWorkout!.time)),
    ),
    (
      key: 'steps',
      title: DataSourcesCopy.steps,
      value: value(
        a.stepsToday,
        () => 'Today, ${TodayCopy.count(a.stepsToday!)}',
      ),
    ),
  ];
}

/// "7 h 10 m", "45 m", "8 h"; each number keeps its unit on its line
/// (no-break spaces).
String hoursMinutes(Duration d) {
  final minutes = (d.inSeconds / 60).round();
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m\u00a0m';
  return m == 0 ? '$h\u00a0h' : '$h\u00a0h $m\u00a0m';
}

/// The footer under the glucose group: a problem with saving when there
/// is one, otherwise where readings are kept.
String glucoseFooter({
  required String? store,
  required bool showsSave,
  WorkoutImportView? save,
  bool saveProblem = false,
}) {
  if (showsSave && save != null && (save.refused || saveProblem)) {
    return save.footer;
  }
  return DataSourcesCopy.keepsAYear(store);
}

/// The Insights footnote: where glucose came from (and whether the health
/// store brought older history), and which activity kinds came from it.
@immutable
final class InsightsSources {
  const InsightsSources({this.glucose, this.olderFrom, this.activity});

  /// "LibreLinkUp" or "Apple Health"; null with no glucose source.
  final String? glucose;

  /// "Older from Apple Health" when the store brought older history.
  final String? olderFrom;

  /// "Sleep, workouts, steps" (only those that arrived) and where they
  /// came from; null when none did.
  final ({String kinds, String store})? activity;

  @override
  bool operator ==(Object other) =>
      other is InsightsSources &&
      other.glucose == glucose &&
      other.olderFrom == olderFrom &&
      other.activity == activity;

  @override
  int get hashCode => Object.hash(glucose, olderFrom, activity);
}

InsightsSources insightsSources({
  required SourcesState sources,
  required HealthArrivals arrivals,
  String? store,
}) {
  final primary = sources.primaryRow;
  final health = sources.secondaryRow;
  final healthOn = health != null && health.state != SourceState.needsSetup;
  final kinds = [
    if (arrivals.lastSleep != null) DataSourcesCopy.sleep,
    if (arrivals.lastWorkout != null) DataSourcesCopy.workouts,
    if (arrivals.stepsToday != null) DataSourcesCopy.steps,
  ];
  return InsightsSources(
    glucose: primary?.name ?? (healthOn ? health.name : null),
    olderFrom: primary != null && arrivals.olderFromHealth && store != null
        ? DataSourcesCopy.olderFromLine(store)
        : null,
    activity: kinds.isEmpty || store == null
        ? null
        : (
            kinds: [
              kinds.first,
              for (final k in kinds.skip(1)) k.toLowerCase(),
            ].join(', '),
            store: store,
          ),
  );
}

/// The time of the primary source's newest stored reading, and "now",
/// for "LibreLinkUp · 2 min ago". Refreshes when readings or the
/// settings change, and every [tick] so the minutes move on.
@immutable
final class NewestReading {
  const NewestReading({required this.now, this.primary});

  final DateTime now;
  final DateTime? primary;

  @override
  bool operator ==(Object other) =>
      other is NewestReading && other.now == now && other.primary == primary;

  @override
  int get hashCode => Object.hash(now, primary);
}

final class NewestReadingCubit extends Cubit<NewestReading> {
  NewestReadingCubit({
    required this.readings,
    required this.settings,
    required this.clock,
    Duration? tick,
  }) : super(NewestReading(now: clock())) {
    _subs
      ..add(readings.changes.listen((_) => unawaited(refresh())))
      ..add(settings.watch().listen((_) => unawaited(refresh())));
    if (tick != null) {
      _timer = Timer.periodic(tick, (_) => unawaited(refresh()));
    }
    unawaited(refresh());
  }

  final GlucoseRepository readings;
  final SettingsStore settings;
  final Clock clock;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _timer;

  static const _windows = [
    Duration(days: 1),
    Duration(days: 7),
    glucoseRetention,
  ];

  Future<void> refresh() async {
    final now = clock();
    final primary = (await settings.read()).primarySource;
    DateTime? newest;
    if (primary != null) {
      final until = now.add(GlucoseSync.clockSkew);
      for (final w in _windows) {
        final got = await readings.raw(now.subtract(w), until, source: primary);
        if (got.isNotEmpty) {
          newest = got.last.time;
          break;
        }
      }
    }
    if (isClosed) return;
    emit(NewestReading(now: now, primary: newest));
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}

/// One kind read from the health store: whether it is on, and how to
/// turn it on (asking for access, then reading).
typedef HealthRead = ({
  WorkoutImportStore store,
  Future<WorkoutImportResult?> Function() enable,
});

/// What "Choose in Apple Health" does now.
@immutable
final class HealthChoice {
  const HealthChoice({
    this.available = false,
    this.asked = false,
    this.busy = false,
  });

  /// False where the phone has no health store; the group is hidden.
  final bool available;

  /// True once glucose and every kind were asked for: the action then
  /// opens the system settings.
  final bool asked;

  /// True while the sheet and the first reads run.
  final bool busy;

  HealthChoice copyWith({bool? asked, bool? busy}) => HealthChoice(
    available: available,
    asked: asked ?? this.asked,
    busy: busy ?? this.busy,
  );

  @override
  bool operator ==(Object other) =>
      other is HealthChoice &&
      other.available == available &&
      other.asked == asked &&
      other.busy == busy;

  @override
  int get hashCode => Object.hash(available, asked, busy);
}

/// "Choose in Apple Health". The first time it shows the store's sheet
/// for glucose, sleep, workouts and steps at once ([askAll]), connects
/// the store's glucose next to any primary and turns on each read. After
/// that, Apple's rules leave the choice to the system settings, which
/// [openSettings] opens; where there is no such page (Health Connect) it
/// asks again.
final class HealthChoiceCubit extends Cubit<HealthChoice> {
  HealthChoiceCubit({
    required this.sources,
    required bool available,
    this.reads = const [],
    this.askAll,
    this.openSettings,
    this.log,
  }) : super(HealthChoice(available: available)) {
    if (!available) return;
    _subs.add(sources.stream.listen((_) => unawaited(_check())));
    for (final r in reads) {
      _subs.add(r.store.watch().listen((_) => unawaited(_check())));
    }
    unawaited(_check());
  }

  final SourcesCubit sources;
  final List<HealthRead> reads;

  /// Shows the one sheet for everything Steady reads; null where the
  /// store has no such call (each kind then asks on its own).
  final Future<bool> Function()? askAll;
  final Future<void> Function()? openSettings;
  final DiagnosticsSink? log;
  final _subs = <StreamSubscription<Object?>>[];

  /// Whether the store's glucose is connected, or there is none to
  /// connect.
  bool get _glucoseConnected {
    final row = sources.state.secondaryRow;
    return row == null || row.state != SourceState.needsSetup;
  }

  Future<bool> _allAsked() async {
    if (!_glucoseConnected) return false;
    for (final r in reads) {
      if (!(await r.store.read()).enabled) return false;
    }
    return true;
  }

  Future<void> _check() async {
    final asked = await _allAsked();
    if (!isClosed && asked != state.asked) emit(state.copyWith(asked: asked));
  }

  Future<void> choose() async {
    if (!state.available || state.busy) return;
    final open = openSettings;
    if (state.asked && open != null) {
      await open();
      return;
    }
    emit(state.copyWith(busy: true));
    try {
      final ask = askAll;
      if (ask != null) {
        try {
          await ask();
        } on Object catch (e) {
          log?.add('health', 'access sheet failed: $e');
        }
      }
      if (!_glucoseConnected) await sources.connectSecondary();
      for (final r in reads) {
        if ((await r.store.read()).enabled) continue;
        try {
          await r.enable();
        } on Object catch (e) {
          log?.add('health', 'read failed: $e');
        }
      }
    } finally {
      if (!isClosed) {
        emit(state.copyWith(busy: false, asked: await _allAsked()));
      }
    }
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
