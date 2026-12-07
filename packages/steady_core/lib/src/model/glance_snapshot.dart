import 'dart:convert';

import 'package:meta/meta.dart';

import 'target_range.dart';
import 'trend.dart';

/// One point of a ready-to-draw curve.
@immutable
final class GlancePoint {
  GlancePoint(DateTime time, this.mgdl) : time = time.toUtc();

  final DateTime time;
  final double mgdl;

  @override
  bool operator ==(Object other) =>
      other is GlancePoint && other.time == time && other.mgdl == mgdl;

  @override
  int get hashCode => Object.hash(time, mgdl);
}

/// How the snapshot reads from [at] on, until the next moment: the age of
/// the reading as words, and whether it is stale by then. Widgets show one
/// moment at a time, so the age moves on without the app running.
@immutable
final class GlanceMoment {
  GlanceMoment(DateTime at, this.ageText, {required this.isStale})
    : at = at.toUtc();

  final DateTime at;

  /// For example "4 min ago" or "Last updated at 14:05".
  final String ageText;
  final bool isStale;

  @override
  bool operator ==(Object other) =>
      other is GlanceMoment &&
      other.at == at &&
      other.ageText == ageText &&
      other.isStale == isStale;

  @override
  int get hashCode => Object.hash(at, ageText, isStale);
}

/// Everything a watch face, complication or home-screen widget needs to
/// draw, computed on the phone. Display strings arrive preformatted so the
/// native side contains no glucose logic.
@immutable
final class GlanceSnapshot {
  GlanceSnapshot({
    required DateTime generatedAt,
    DateTime? readingTime,
    this.mgdl,
    required this.valueText,
    required this.unitLabel,
    this.trend,
    this.trendLabel = '',
    this.band,
    this.bandLabel = '',
    required this.isStale,
    required this.targetLow,
    required this.targetHigh,
    List<GlancePoint> last3Hours = const [],
    List<GlancePoint> last12Hours = const [],
    double? chartLow,
    double? chartHigh,
    List<GlanceMoment> moments = const [],
    this.score,
  }) : generatedAt = generatedAt.toUtc(),
       readingTime = readingTime?.toUtc(),
       last3Hours = List.unmodifiable(last3Hours),
       last12Hours = List.unmodifiable(last12Hours),
       chartLow = chartLow ?? targetLow,
       chartHigh = chartHigh ?? targetHigh,
       moments = List.unmodifiable(moments);

  /// Bumped when the JSON form changes in a way native readers must handle.
  static const schemaVersion = 1;

  final DateTime generatedAt;

  /// Time of the latest reading, or null when there is none yet.
  final DateTime? readingTime;
  final double? mgdl;

  /// The latest value in the person's unit, for example `112` or `6.2`,
  /// or a placeholder such as `--` when there is no reading.
  final String valueText;
  final String unitLabel;

  /// Null when the reading is stale or no trend can be told.
  final Trend? trend;

  /// The trend in words for screen readers, e.g. "Rising".
  final String trendLabel;

  /// Where the latest value sits against the target range; null without
  /// a reading.
  final GlucoseBand? band;

  /// The band in words, e.g. "In range"; empty without a fresh reading.
  final String bandLabel;

  /// Stale when the snapshot was made. [moments] say when that changes.
  final bool isStale;

  /// Target limits in mg/dL, for the range band behind the curve.
  final double targetLow;
  final double targetHigh;

  /// Already downsampled curves, oldest first.
  final List<GlancePoint> last3Hours;
  final List<GlancePoint> last12Hours;

  /// The vertical scale for the curves, in mg/dL: it always holds the
  /// target range and every point, with a little room.
  final double chartLow;
  final double chartHigh;

  /// The age line over time, oldest first. The first starts at
  /// [generatedAt]; the last holds until a new snapshot arrives.
  final List<GlanceMoment> moments;

  /// Today's 0 to 100 score, if it can be computed yet.
  final int? score;

  static List<Object?> _curveToJson(List<GlancePoint> points) => [
    for (final p in points) [p.time.millisecondsSinceEpoch, p.mgdl],
  ];

  static List<GlancePoint> _curveFromJson(Object? json) => [
    for (final p in (json as List<Object?>? ?? const []))
      GlancePoint(
        DateTime.fromMillisecondsSinceEpoch(
          ((p as List<Object?>)[0] as num).toInt(),
          isUtc: true,
        ),
        (p[1] as num).toDouble(),
      ),
  ];

  /// Times are epoch milliseconds; curves are `[time, mgdl]` pairs.
  Map<String, Object?> toJson() => {
    'v': schemaVersion,
    'generatedAt': generatedAt.millisecondsSinceEpoch,
    'readingTime': readingTime?.millisecondsSinceEpoch,
    'mgdl': mgdl,
    'valueText': valueText,
    'unitLabel': unitLabel,
    'trend': trend?.name,
    'trendLabel': trendLabel,
    'band': band?.name,
    'bandLabel': bandLabel,
    'isStale': isStale,
    'targetLow': targetLow,
    'targetHigh': targetHigh,
    'last3Hours': _curveToJson(last3Hours),
    'last12Hours': _curveToJson(last12Hours),
    'chartLow': chartLow,
    'chartHigh': chartHigh,
    'moments': [
      for (final m in moments)
        {
          'at': m.at.millisecondsSinceEpoch,
          'ageText': m.ageText,
          'isStale': m.isStale,
        },
    ],
    'score': score,
  };

  factory GlanceSnapshot.fromJson(Map<String, Object?> json) {
    DateTime? time(Object? ms) => ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch((ms as num).toInt(), isUtc: true);
    final trendName = json['trend'] as String?;
    final bandName = json['band'] as String?;
    return GlanceSnapshot(
      generatedAt: time(json['generatedAt'])!,
      readingTime: time(json['readingTime']),
      mgdl: (json['mgdl'] as num?)?.toDouble(),
      valueText: json['valueText'] as String,
      unitLabel: json['unitLabel'] as String,
      trend: trendName == null ? null : Trend.values.byName(trendName),
      trendLabel: json['trendLabel'] as String? ?? '',
      band: bandName == null ? null : GlucoseBand.values.byName(bandName),
      bandLabel: json['bandLabel'] as String? ?? '',
      isStale: json['isStale'] as bool,
      targetLow: (json['targetLow'] as num).toDouble(),
      targetHigh: (json['targetHigh'] as num).toDouble(),
      last3Hours: _curveFromJson(json['last3Hours']),
      last12Hours: _curveFromJson(json['last12Hours']),
      chartLow: (json['chartLow'] as num?)?.toDouble(),
      chartHigh: (json['chartHigh'] as num?)?.toDouble(),
      moments: [
        for (final m in (json['moments'] as List<Object?>? ?? const []))
          GlanceMoment(
            time((m as Map<String, Object?>)['at'])!,
            m['ageText'] as String,
            isStale: m['isStale'] as bool,
          ),
      ],
      score: (json['score'] as num?)?.toInt(),
    );
  }

  static bool _sameList<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is GlanceSnapshot &&
      other.generatedAt == generatedAt &&
      other.readingTime == readingTime &&
      other.mgdl == mgdl &&
      other.valueText == valueText &&
      other.unitLabel == unitLabel &&
      other.trend == trend &&
      other.trendLabel == trendLabel &&
      other.band == band &&
      other.bandLabel == bandLabel &&
      other.isStale == isStale &&
      other.targetLow == targetLow &&
      other.targetHigh == targetHigh &&
      _sameList(other.last3Hours, last3Hours) &&
      _sameList(other.last12Hours, last12Hours) &&
      other.chartLow == chartLow &&
      other.chartHigh == chartHigh &&
      _sameList(other.moments, moments) &&
      other.score == score;

  @override
  int get hashCode => Object.hashAll([
    generatedAt,
    readingTime,
    mgdl,
    valueText,
    unitLabel,
    trend,
    trendLabel,
    band,
    bandLabel,
    isStale,
    targetLow,
    targetHigh,
    Object.hashAll(last3Hours),
    Object.hashAll(last12Hours),
    chartLow,
    chartHigh,
    Object.hashAll(moments),
    score,
  ]);

  /// True when [other] differs only in when it was made: the moments of
  /// both follow from the same reading, so a widget showing this one needs
  /// no reload.
  bool sameContentAs(GlanceSnapshot other) {
    String content(GlanceSnapshot s) => jsonEncode(
      s.toJson()
        ..remove('generatedAt')
        ..remove('moments'),
    );
    return content(this) == content(other);
  }
}
