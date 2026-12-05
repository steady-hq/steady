import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:meta/meta.dart';
import 'package:steady_core/steady_core.dart';

import '../copy/shell_copy.dart';
import '../sources/source_catalog.dart';

@immutable
final class SettingsState {
  const SettingsState({
    required this.loaded,
    required this.settings,
    required this.rangeText,
    required this.sourceName,
  });

  factory SettingsState.from(
    AppSettings s,
    SourceCatalog catalog, {
    bool loaded = true,
  }) => SettingsState(
    loaded: loaded,
    settings: s,
    rangeText: ShellCopy.range(s.targetRange, s.unit),
    sourceName: catalog.byId(s.activeSource)?.name,
  );

  /// False until the store has answered once.
  final bool loaded;
  final AppSettings settings;

  /// e.g. "70–180 mg/dL".
  final String rangeText;

  /// Name of the active source, or null when none is connected.
  final String? sourceName;

  GlucoseUnit get unit => settings.unit;
  bool get onboardingComplete => settings.onboardingComplete;

  @override
  bool operator ==(Object other) =>
      other is SettingsState &&
      other.loaded == loaded &&
      other.settings == settings &&
      other.rangeText == rangeText &&
      other.sourceName == sourceName;

  @override
  int get hashCode => Object.hash(loaded, settings, rangeText, sourceName);
}

/// The person's settings as the app shows them. Every screen that formats
/// glucose reads the unit from here.
final class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit({required this.store, required this.catalog})
    : super(SettingsState.from(const AppSettings(), catalog, loaded: false)) {
    _sub = store.watch().listen((s) {
      if (!isClosed) emit(SettingsState.from(s, catalog));
    });
  }

  final SettingsStore store;
  final SourceCatalog catalog;
  late final StreamSubscription<AppSettings> _sub;

  Future<void> setUnit(GlucoseUnit unit) async {
    final s = await store.read();
    await store.write(s.copyWith(unit: unit));
  }

  /// Switches to [preset]. A published preset brings its own limits;
  /// [RangePreset.custom] keeps the current ones so they can be edited.
  Future<void> choosePreset(RangePreset preset) async {
    final s = await store.read();
    await store.write(
      s.copyWith(
        rangePreset: preset,
        targetRange: preset.range ?? s.targetRange,
      ),
    );
  }

  /// Moves one limit a step up or down. Any edit makes the range custom.
  /// Does nothing when no allowed step keeps the limits in order.
  Future<void> stepEdge(RangeEdge edge, {required bool up}) async {
    final s = await store.read();
    final next = s.targetRange.step(edge, up: up);
    if (next == null) return;
    await store.write(
      s.copyWith(targetRange: next, rangePreset: RangePreset.custom),
    );
  }

  /// Turns fetching newer Learn reads on or off.
  Future<void> setOnlineReads(bool on) async {
    final s = await store.read();
    await store.write(s.copyWith(onlineReads: on));
  }

  /// Saves the name printed on shared reports, trimmed.
  Future<void> setReportName(String name) async {
    final s = await store.read();
    final trimmed = name.trim();
    if (trimmed == s.reportName) return;
    await store.write(s.copyWith(reportName: trimmed));
  }

  Future<void> resetTargetRange() => choosePreset(RangePreset.standard);

  @override
  Future<void> close() async {
    await _sub.cancel();
    return super.close();
  }
}
