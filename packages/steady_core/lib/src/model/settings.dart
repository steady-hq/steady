import 'package:meta/meta.dart';

import '../units.dart';
import 'source_id.dart';
import 'target_range.dart';

/// The person's choices. Secrets never live here; see `SecretStore`.
@immutable
final class AppSettings {
  const AppSettings({
    this.unit = GlucoseUnit.mgdl,
    this.targetRange = TargetRange.standard,
    this.rangePreset = RangePreset.standard,
    this.activeSource,
    this.activeSourceOn = true,
    this.disclaimerAccepted = false,
    this.onboardingComplete = false,
    this.chartHintSeen = false,
    this.liveActivity = false,
    this.onlineReads = true,
    this.reportName = '',
  });

  final GlucoseUnit unit;
  final TargetRange targetRange;

  /// Where [targetRange] came from. For any preset but
  /// [RangePreset.custom], [targetRange] equals the preset's range.
  final RangePreset rangePreset;

  /// The published goals for the chosen preset; null for a custom range
  /// or a preset without goals.
  RangeGoals? get rangeGoals => rangePreset.goals;

  /// The one glucose source in use, or null before any is connected.
  final SourceId? activeSource;

  /// The primary glucose source: [activeSource], unless that is the
  /// health store, whose glucose is always secondary (it fills gaps and
  /// brings older history, and is all there is with no primary).
  SourceId? get primarySource =>
      activeSource == SourceId.health ? null : activeSource;

  /// Whether [activeSource] brings new readings. Off keeps it chosen and
  /// signed in, but nothing is fetched from it and nothing of it is saved
  /// to the health store ("Use LibreLinkUp" off). Choosing a source turns
  /// it on again.
  final bool activeSourceOn;
  final bool disclaimerAccepted;
  final bool onboardingComplete;

  /// Whether the Home chart has been dragged or read once, so the line
  /// that says how is no longer needed.
  final bool chartHintSeen;

  /// Whether the latest reading is shown live on the Lock Screen and in
  /// the Dynamic Island.
  final bool liveActivity;

  /// Whether newer Learn reads are fetched from the project's site (at
  /// most once a day, a plain request that carries nothing about the
  /// person). Off: only the reads that came with the app.
  final bool onlineReads;

  /// The name printed at the top of a shared report; empty for none.
  /// Kept only on this phone.
  final String reportName;

  AppSettings copyWith({
    GlucoseUnit? unit,
    TargetRange? targetRange,
    RangePreset? rangePreset,
    SourceId? Function()? activeSource,
    bool? activeSourceOn,
    bool? disclaimerAccepted,
    bool? onboardingComplete,
    bool? chartHintSeen,
    bool? liveActivity,
    bool? onlineReads,
    String? reportName,
  }) => AppSettings(
    unit: unit ?? this.unit,
    targetRange: targetRange ?? this.targetRange,
    rangePreset: rangePreset ?? this.rangePreset,
    activeSource: activeSource != null ? activeSource() : this.activeSource,
    activeSourceOn: activeSourceOn ?? this.activeSourceOn,
    disclaimerAccepted: disclaimerAccepted ?? this.disclaimerAccepted,
    onboardingComplete: onboardingComplete ?? this.onboardingComplete,
    chartHintSeen: chartHintSeen ?? this.chartHintSeen,
    liveActivity: liveActivity ?? this.liveActivity,
    onlineReads: onlineReads ?? this.onlineReads,
    reportName: reportName ?? this.reportName,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.unit == unit &&
      other.targetRange == targetRange &&
      other.rangePreset == rangePreset &&
      other.activeSource == activeSource &&
      other.activeSourceOn == activeSourceOn &&
      other.disclaimerAccepted == disclaimerAccepted &&
      other.onboardingComplete == onboardingComplete &&
      other.chartHintSeen == chartHintSeen &&
      other.liveActivity == liveActivity &&
      other.onlineReads == onlineReads &&
      other.reportName == reportName;

  @override
  int get hashCode => Object.hash(
    unit,
    targetRange,
    rangePreset,
    activeSource,
    activeSourceOn,
    disclaimerAccepted,
    onboardingComplete,
    chartHintSeen,
    liveActivity,
    onlineReads,
    reportName,
  );
}
