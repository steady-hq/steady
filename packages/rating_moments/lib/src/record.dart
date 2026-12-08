import 'dart:convert';

/// One rating ask: when, and in which app version.
final class RatingAsk {
  RatingAsk(DateTime at, this.version) : at = at.toUtc();

  final DateTime at;
  final String version;

  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'version': version,
  };

  static RatingAsk? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = DateTime.tryParse('${json['at']}');
    final version = json['version'];
    if (at == null || version is! String) return null;
    return RatingAsk(at, version);
  }

  @override
  bool operator ==(Object other) =>
      other is RatingAsk && other.at == at && other.version == version;

  @override
  int get hashCode => Object.hash(at, version);
}

/// What the device remembers about rating asks. Immutable; the `with*`
/// methods return changed copies.
final class RatingRecord {
  RatingRecord({
    DateTime? firstSeen,
    Iterable<String> activeDays = const [],
    Iterable<RatingAsk> asks = const [],
    DateTime? lastTrouble,
    this.forceQualified = false,
  }) : firstSeen = firstSeen?.toUtc(),
       activeDays = List.unmodifiable(activeDays.toSet().toList()..sort()),
       asks = List.unmodifiable(asks),
       lastTrouble = lastTrouble?.toUtc();

  /// When the app first ran with this record; null before the first load.
  final DateTime? firstSeen;

  /// Local calendar days, as `yyyy-mm-dd`, on which the person was active.
  /// Sorted, oldest first.
  final List<String> activeDays;

  /// Every ask still within a year, oldest first.
  final List<RatingAsk> asks;

  /// The last time something went wrong or looked bad.
  final DateTime? lastTrouble;

  /// Test builds only: treat the person as a regular, so the moments can
  /// be tried without waiting two weeks.
  final bool forceQualified;

  RatingAsk? get lastAsk => asks.isEmpty ? null : asks.last;

  RatingRecord copyWith({
    DateTime? firstSeen,
    Iterable<String>? activeDays,
    Iterable<RatingAsk>? asks,
    DateTime? lastTrouble,
    bool? forceQualified,
  }) => RatingRecord(
    firstSeen: firstSeen ?? this.firstSeen,
    activeDays: activeDays ?? this.activeDays,
    asks: asks ?? this.asks,
    lastTrouble: lastTrouble ?? this.lastTrouble,
    forceQualified: forceQualified ?? this.forceQualified,
  );

  String encode() => jsonEncode({
    'v': 1,
    if (firstSeen case final f?) 'firstSeen': f.toIso8601String(),
    'activeDays': activeDays,
    'asks': [for (final a in asks) a.toJson()],
    if (lastTrouble case final t?) 'lastTrouble': t.toIso8601String(),
    if (forceQualified) 'forceQualified': true,
  });

  /// Reads [encode]'s output. Anything unreadable gives an empty record,
  /// so a damaged file can only delay an ask, never cause one.
  static RatingRecord decode(String? text) {
    if (text == null || text.isEmpty) return RatingRecord();
    try {
      final json = jsonDecode(text);
      if (json is! Map) return RatingRecord();
      final days = json['activeDays'];
      final asks = json['asks'];
      return RatingRecord(
        firstSeen: DateTime.tryParse('${json['firstSeen']}'),
        activeDays: [
          if (days is List)
            for (final d in days)
              if (d is String && _dayKey.hasMatch(d)) d,
        ],
        asks: [
          if (asks is List)
            for (final a in asks) ?RatingAsk.fromJson(a),
        ],
        lastTrouble: DateTime.tryParse('${json['lastTrouble']}'),
        forceQualified: json['forceQualified'] == true,
      );
    } on FormatException {
      return RatingRecord();
    }
  }

  static final _dayKey = RegExp(r'^\d{4}-\d{2}-\d{2}$');
}

/// The local calendar day of [time] as `yyyy-mm-dd`.
String dayKey(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}';
}

/// The last [count] local days up to and including [now]'s, newest first.
List<String> recentDays(DateTime now, int count) {
  final t = now.toLocal();
  return [
    // Built from the calendar date at noon, so a daylight-saving change
    // never skips or repeats a day.
    for (var i = 0; i < count; i++)
      dayKey(DateTime(t.year, t.month, t.day - i, 12)),
  ];
}
