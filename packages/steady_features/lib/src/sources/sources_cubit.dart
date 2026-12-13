import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/shell_copy.dart';
import 'setup_cubit.dart';
import 'source_catalog.dart';

/// One row of the source list.
@immutable
final class SourceRowState {
  const SourceRowState({
    required this.id,
    required this.name,
    required this.description,
    required this.tag,
    required this.state,
    required this.statusText,
    required this.active,
    this.status = const SourceStatus.needsSetup(),
    this.account,
    this.needsLogin = false,
  });

  final SourceId id;
  final String name;
  final String description;
  final String? tag;
  final SourceState state;
  final String statusText;

  /// True for the one source in use.
  final bool active;

  /// The source's full status, with its error kind and detail.
  final SourceStatus status;

  /// The signed-in account of a source that has one; null otherwise.
  final SourceAccount? account;

  /// True for a source that signs in to an account (LibreLinkUp).
  final bool needsLogin;

  @override
  bool operator ==(Object other) =>
      other is SourceRowState &&
      other.id == id &&
      other.name == name &&
      other.description == description &&
      other.tag == tag &&
      other.state == state &&
      other.statusText == statusText &&
      other.active == active &&
      other.status == status &&
      other.account == account &&
      other.needsLogin == needsLogin;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    tag,
    state,
    statusText,
    active,
    status,
    account,
    needsLogin,
  );
}

@immutable
final class SourcesState {
  const SourcesState({
    required this.rows,
    this.active,
    this.primaryOn = true,
    this.secondary,
  });

  final List<SourceRowState> rows;

  /// The source chosen in the settings, Apple Health included when it was
  /// picked as the source before it became secondary.
  final SourceId? active;

  /// Whether the primary brings new readings ("Use LibreLinkUp"). Off
  /// keeps it chosen and signed in.
  final bool primaryOn;

  /// The health store's glucose source, which fills gaps and older
  /// history next to the primary; null where there is none.
  final SourceId? secondary;

  /// The primary glucose source: [active], unless that is the
  /// [secondary], which is never primary. Null with no primary.
  SourceId? get primary => active == secondary ? null : active;

  SourceRowState? get activeRow {
    for (final r in rows) {
      if (r.active) return r;
    }
    return null;
  }

  /// The primary's row, with its name and status; null with no primary.
  SourceRowState? get primaryRow => _row(primary);

  /// The health store's row: connected or not, and its status. Null where
  /// there is none.
  SourceRowState? get secondaryRow => _row(secondary);

  SourceRowState? _row(SourceId? id) {
    if (id == null) return null;
    for (final r in rows) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is SourcesState &&
      other.active == active &&
      other.primaryOn == primaryOn &&
      other.secondary == secondary &&
      _listEquals(other.rows, rows);

  @override
  int get hashCode =>
      Object.hash(active, primaryOn, secondary, Object.hashAll(rows));
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The list of glucose sources, their live status and which one is active.
/// Starting a setup returns a [SetupCubit]; when it finishes, the source
/// becomes the active one and onboarding is marked complete.
///
/// The primary can be turned off and on with [setPrimaryOn], keeping its
/// sign-in; [disconnect] signs out. [secondary] is the health store's
/// glucose source, never a primary.
final class SourcesCubit extends Cubit<SourcesState> {
  SourcesCubit({
    required this.catalog,
    required this.settings,
    this.log,
    this.secondary = SourceId.health,
    this.beforePersonChosen,
    this.onPersonChosen,
  }) : super(
         SourcesState(
           rows: _rows(catalog, {}, null),
           secondary: catalog.byId(secondary) == null ? null : secondary,
         ),
       ) {
    for (final o in catalog.options) {
      _subs.add(
        o.source.status.listen((s) {
          _status[o.id] = s;
          log?.add(
            'source',
            '${o.id}: ${s.state.name}'
                '${s.error == null ? '' : ' (${s.error!.name})'}'
                '${s.detail == null ? '' : ' ${s.detail}'}',
          );
          _emit();
        }),
      );
    }
    _subs.add(
      settings.watch().listen((s) {
        _active = s.activeSource;
        _on = s.activeSourceOn;
        _emit();
      }),
    );
  }

  final SourceCatalog catalog;
  final SettingsStore settings;
  final DiagnosticsSink? log;

  /// The health store's source id; shown as secondary when the catalog
  /// has it.
  final SourceId secondary;

  /// Runs before a source starts showing another person's glucose, while
  /// nothing of theirs is stored yet: the app turns off saving to the
  /// health store, so one person's readings never land next to another's
  /// there without the person choosing it.
  final Future<void> Function(SourceId id)? beforePersonChosen;

  /// Runs after a source starts showing another person's glucose, to drop
  /// the readings it stored for the one before and sync again (the app's
  /// `ActiveSourceSync.restart`).
  final Future<void> Function(SourceId id)? onPersonChosen;
  final _status = <SourceId, SourceStatus>{};
  SourceId? _active;
  bool _on = true;
  final _subs = <StreamSubscription<Object?>>[];

  static List<SourceRowState> _rows(
    SourceCatalog catalog,
    Map<SourceId, SourceStatus> status,
    SourceId? active,
  ) => [
    for (final o in catalog.options)
      () {
        final s = status[o.id] ?? const SourceStatus.needsSetup();
        return SourceRowState(
          id: o.id,
          name: o.name,
          description: o.description,
          tag: o.tag,
          state: s.state,
          statusText: ShellCopy.sourceState(s),
          active: o.id == active,
          status: s,
          account: switch (o.source) {
            final AccountSource a => a.account,
            _ => null,
          },
          needsLogin: o.source.capabilities.needsLogin,
        );
      }(),
  ];

  void _emit() {
    if (isClosed) return;
    emit(
      SourcesState(
        rows: _rows(catalog, _status, _active),
        active: _active,
        primaryOn: _on,
        secondary: state.secondary,
      ),
    );
  }

  /// Starts the setup flow of [id]. The caller owns the returned Cubit and
  /// closes it when the setup screen goes away.
  SetupCubit startSetup(SourceId id) {
    final option = catalog.byId(id);
    if (option == null) throw ArgumentError('Unknown source $id');
    log?.add('setup', '$id: started');
    return SetupCubit(
      flow: option.source.createSetupFlow(),
      sourceName: option.name,
      onDone: () => activate(id),
      log: log,
    );
  }

  /// Makes [id] the source in use and completes onboarding. The
  /// [secondary] never replaces a primary: connecting it next to one
  /// keeps the primary in use.
  Future<void> activate(SourceId id) async {
    final current = await settings.read();
    final primary = current.activeSource;
    if (id == state.secondary && primary != null && primary != id) {
      log?.add('setup', '$id: connected next to $primary');
      if (!current.onboardingComplete) {
        await settings.write(current.copyWith(onboardingComplete: true));
      }
      return;
    }
    log?.add('setup', '$id: active');
    await settings.write(
      current.copyWith(
        activeSource: () => id,
        activeSourceOn: true,
        onboardingComplete: true,
      ),
    );
  }

  /// Connects the [secondary] without a setup screen: answers its first
  /// step (the system permission sheet) and reports whether it ended
  /// connected. A primary stays in use; with none, the secondary is what
  /// glucose comes from.
  Future<bool> connectSecondary() async {
    final id = state.secondary;
    final option = catalog.byId(id);
    if (id == null || option == null) return false;
    final flow = option.source.createSetupFlow();
    try {
      final first = flow.current;
      if (first is SetupInfo || first is SetupPermission) {
        await flow.submit(const SetupContinue());
      }
      final done = flow.current is SetupDone;
      log?.add('setup', '$id: ${done ? 'connected' : 'not connected'}');
      if (done) await activate(id);
      return done;
    } finally {
      await flow.cancel();
    }
  }

  /// Asks [id] again whom its account follows, so the person choice is
  /// current. Quiet when it fails or the source has no such choice.
  Future<void> refreshPeople(SourceId id) async {
    if (_people(id) case final source?) {
      await source.refreshPeople();
      _emit();
    }
  }

  /// Makes [id] show the glucose of [personId], one of the people its
  /// account follows, then drops what it stored for the person before and
  /// syncs again ([onPersonChosen]). Does nothing for the person already
  /// shown.
  Future<void> choosePerson(SourceId id, String personId) async {
    final source = _people(id);
    if (source == null || source.account?.personId == personId) return;
    if (!source.account!.people.any((p) => p.id == personId)) {
      throw ArgumentError.value(personId, 'personId', 'not followed');
    }
    await beforePersonChosen?.call(id);
    await source.choosePerson(personId);
    log?.add('source', '$id: showing another followed person');
    _emit();
    await onPersonChosen?.call(id);
  }

  PersonChoiceSource? _people(SourceId id) =>
      switch (catalog.byId(id)?.source) {
        final PersonChoiceSource s => s,
        _ => null,
      };

  /// Turns the primary source off (no new readings, still signed in) or
  /// on again. Does nothing with no primary.
  Future<void> setPrimaryOn(bool on) async {
    final current = await settings.read();
    final id = current.activeSource;
    if (id == null || id == state.secondary) return;
    if (current.activeSourceOn == on) return;
    log?.add('source', '$id: ${on ? 'on' : 'off'}');
    await settings.write(current.copyWith(activeSourceOn: on));
  }

  /// Signs out of [id]: forgets its connection. If it was active, no
  /// source is active. To keep the sign-in, use [setPrimaryOn].
  Future<void> disconnect(SourceId id) async {
    final option = catalog.byId(id);
    if (option == null) return;
    await option.source.disconnect();
    log?.add('source', '$id: disconnected');
    final current = await settings.read();
    if (current.activeSource == id) {
      await settings.write(
        current.copyWith(activeSource: () => null, activeSourceOn: true),
      );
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

/// Where the shell writes events for the diagnostics screen.
abstract interface class DiagnosticsSink {
  void add(String tag, String message);
}
