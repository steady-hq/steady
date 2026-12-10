import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

/// Texts for the workout import row in Settings > Data sources.
abstract final class WorkoutImportCopy {
  static const title = 'Workouts';

  /// Under the row: what the import does.
  static String footer(String store) =>
      'Workouts saved in $store show up on Home as activity. Edit or delete '
      'them like anything you log.';

  /// Under the row after the access sheet was declined.
  static String declined(String store) =>
      'Steady can’t read workouts yet. Allow Workouts for Steady in $store, '
      'then try again.';

  /// Under the row when the last import failed.
  static String failed(String store) =>
      'Couldn’t read workouts from $store. Steady tries again when you '
      'next open the app.';
}

/// Texts for the sleep import row in Settings > Data sources.
abstract final class SleepImportCopy {
  static const title = 'Sleep';

  /// Under the row: what the import does.
  static String footer(String store) =>
      'Time asleep from $store shades the chart, and each night shows on '
      'Home with your glucose while asleep.';

  /// Under the row after the access sheet was declined.
  static String declined(String store) =>
      'Steady can’t read sleep yet. Allow Sleep for Steady in $store, then '
      'try again.';

  /// Under the row when the last read failed.
  static String failed(String store) =>
      'Couldn’t read sleep from $store. Steady tries again when you next '
      'open the app.';
}

/// Texts for the steps import row in Settings > Data sources.
abstract final class StepsImportCopy {
  static const title = 'Steps';

  /// Under the row: what the import does.
  static String footer(String store) =>
      'Steps from $store show on Home, for the day and after each meal, '
      'and count as activity in Insights.';

  /// Under the row after the access sheet was declined.
  static String declined(String store) =>
      'Steady can’t read steps yet. Allow Steps for Steady in $store, then '
      'try again.';

  /// Under the row when the last read failed.
  static String failed(String store) =>
      'Couldn’t read steps from $store. Steady tries again when you next '
      'open the app.';
}

/// Texts for the switch in Settings > Data sources that saves glucose to
/// the health store. Shown only while glucose comes from somewhere other
/// than that store.
abstract final class GlucoseExportCopy {
  static String title(String store) => 'Save to $store';

  /// Under the title: what is saved.
  static String subtitle(String source) => 'Glucose from $source';

  /// Under the section: what saving does.
  static String footer(String store) =>
      'Each reading Steady receives is saved to $store too, so other apps '
      'can use it. Readings already in $store are not saved twice.';

  /// Under the section after the access sheet was declined.
  static String declined(String store) =>
      'Steady can’t save glucose yet. Allow Blood Glucose for Steady in '
      '$store, then try again.';

  /// Under the section when the last save failed.
  static String failed(String store) =>
      'Couldn’t save to $store. Steady tries again with the next reading.';
}

/// What a Settings import row shows.
@immutable
final class WorkoutImportView {
  const WorkoutImportView({
    required this.available,
    this.loaded = false,
    this.enabled = false,
    this.busy = false,
    this.footer = '',
    this.refused = false,
  });

  /// False where the phone has no health store; the row is hidden.
  final bool available;

  /// False until the store has answered once.
  final bool loaded;
  final bool enabled;

  /// True while the access sheet or the first import runs.
  final bool busy;
  final String footer;

  /// True when the store refuses what the switch is on for, though the
  /// person turned it on (saving glucose turned off in Apple Health's
  /// settings). The switch then shows off and [footer] says where to
  /// allow it.
  final bool refused;

  /// What the switch shows: on, and not [refused].
  bool get showsOn => enabled && !refused;

  WorkoutImportView copyWith({
    bool? loaded,
    bool? enabled,
    bool? busy,
    String? footer,
    bool? refused,
  }) => WorkoutImportView(
    available: available,
    loaded: loaded ?? this.loaded,
    enabled: enabled ?? this.enabled,
    busy: busy ?? this.busy,
    footer: footer ?? this.footer,
    refused: refused ?? this.refused,
  );

  @override
  bool operator ==(Object other) =>
      other is WorkoutImportView &&
      other.available == available &&
      other.loaded == loaded &&
      other.enabled == enabled &&
      other.busy == busy &&
      other.footer == footer &&
      other.refused == refused;

  @override
  int get hashCode =>
      Object.hash(available, loaded, enabled, busy, footer, refused);
}

/// One "import from the health store" switch in Settings. Turning it on
/// shows the store's access sheet, then imports the last two weeks.
/// [WorkoutImportCubit], [SleepImportCubit] and [StepsImportCubit] are
/// the ones there are.
base class ImportSwitchCubit extends Cubit<WorkoutImportView> {
  ImportSwitchCubit({
    required String? storeName,
    required this._enable,
    required this._disable,
    required this.store,
    required String Function(String store) footer,
    required this._declined,
    required this._failed,
  }) : _name = storeName ?? '',
       _footer = footer,
       super(
         WorkoutImportView(
           available: storeName != null,
           footer: storeName == null ? '' : footer(storeName),
         ),
       ) {
    if (storeName == null) return;
    _sub = store.watch().listen((s) {
      if (isClosed) return;
      emit(state.copyWith(loaded: true, enabled: s.enabled));
    });
  }

  final WorkoutImportStore store;
  final String _name;
  final Future<WorkoutImportResult?> Function()? _enable;
  final Future<void> Function()? _disable;
  final String Function(String) _footer, _declined, _failed;
  StreamSubscription<WorkoutImportState>? _sub;

  /// The health store's name, such as "Apple Health"; empty when none.
  String get storeName => _name;

  /// True when the last attempt left a message other than the usual line.
  bool get hasProblem => state.footer != _footer(_name);

  /// Turns the import on (asking for access first) or off.
  Future<void> setEnabled(bool on) async {
    final enable = _enable, disable = _disable;
    if (enable == null || disable == null || state.busy) return;
    final footer = _footer(_name);
    if (!on) {
      await disable();
      if (!isClosed) emit(state.copyWith(footer: footer));
      return;
    }
    emit(state.copyWith(busy: true));
    WorkoutImportResult? result;
    Object? error;
    try {
      result = await enable();
      error = result?.error;
    } on Object catch (e) {
      error = e;
    }
    if (isClosed) return;
    emit(
      state.copyWith(
        busy: false,
        footer: error != null
            ? _failed(_name)
            : result != null
            ? footer
            : _declined(_name),
      ),
    );
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}

/// The "Workouts" switch in Settings > Data sources.
final class WorkoutImportCubit extends ImportSwitchCubit {
  WorkoutImportCubit({required WorkoutImporter? importer, required super.store})
    : super(
        storeName: importer?.source.name,
        enable: importer?.enable,
        disable: importer?.disable,
        footer: WorkoutImportCopy.footer,
        declined: WorkoutImportCopy.declined,
        failed: WorkoutImportCopy.failed,
      );
}

/// The "Sleep" switch in Settings > Data sources.
final class SleepImportCubit extends ImportSwitchCubit {
  SleepImportCubit({required SleepImporter? importer, required super.store})
    : super(
        storeName: importer?.source.name,
        enable: importer?.enable,
        disable: importer?.disable,
        footer: SleepImportCopy.footer,
        declined: SleepImportCopy.declined,
        failed: SleepImportCopy.failed,
      );
}

/// The "Save to Apple Health" switch in Settings > Data sources. Turning
/// it on shows the store's save sheet, then saves the last two weeks.
///
/// While it is on, [checkAccess] asks the store whether saving is still
/// allowed (at start, after turning it on, and on resume); when the store
/// refuses, the state is [WorkoutImportView.refused].
final class GlucoseExportCubit extends ImportSwitchCubit {
  GlucoseExportCubit({required GlucoseExporter? exporter, required super.store})
    : _target = exporter?.target,
      super(
        storeName: exporter?.target.name,
        enable: exporter == null ? null : () => _enableExport(exporter),
        disable: exporter?.disable,
        footer: GlucoseExportCopy.footer,
        declined: GlucoseExportCopy.declined,
        failed: GlucoseExportCopy.failed,
      ) {
    if (exporter != null) unawaited(checkAccess());
  }

  final GlucoseExportTarget? _target;

  /// Asks the store whether saving is allowed and sets
  /// [WorkoutImportView.refused]: true only while the switch is on and the
  /// store says no. A store that does not tell, or fails to answer, leaves
  /// the state as it is.
  Future<void> checkAccess() async {
    final target = _target;
    if (target == null) return;
    final bool refused;
    try {
      final on = (await store.read()).enabled;
      refused = on && await target.canWrite() == false;
    } on Object {
      return;
    }
    if (isClosed || refused == state.refused) return;
    emit(
      state.copyWith(
        refused: refused,
        footer: refused
            ? GlucoseExportCopy.declined(storeName)
            : GlucoseExportCopy.footer(storeName),
      ),
    );
  }

  @override
  Future<void> setEnabled(bool on) async {
    await super.setEnabled(on);
    await checkAccess();
  }

  /// Whether the switch shows while glucose comes from [active]: never
  /// for the health store itself, the sample data, or no source.
  bool showsFor(SourceId? active) => state.available && isExportable(active);

  static Future<WorkoutImportResult?> _enableExport(GlucoseExporter e) async {
    final r = await e.enable();
    return r == null
        ? null
        : WorkoutImportResult(added: r.saved, error: r.error);
  }
}

/// The "Steps" switch in Settings > Data sources.
final class StepsImportCubit extends ImportSwitchCubit {
  StepsImportCubit({required StepsImporter? importer, required super.store})
    : super(
        storeName: importer?.source.name,
        enable: importer?.enable,
        disable: importer?.disable,
        footer: StepsImportCopy.footer,
        declined: StepsImportCopy.declined,
        failed: StepsImportCopy.failed,
      );
}
