import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:steady/features/report/report_pdf.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

/// Monday 30 November 2026, 21:00 local.
final now = DateTime(2026, 11, 30, 21);

/// Four weeks of readings every five minutes shaped like real days: a
/// flat night, three meal rises, a few short lows before dawn, one very
/// high evening and a two-hour sensor gap, from a fixed seed.
InsightsData sampleData({GlucoseUnit unit = GlucoseUnit.mgdl}) {
  final random = math.Random(7);
  final readings = <GlucoseReading>[];
  final meals = <MealEntry>[];
  final activities = <ActivityEntry>[];
  final first = DateTime(2026, 11, 3);
  for (var d = 0; d < 28; d++) {
    final day = DateTime(first.year, first.month, first.day + d);
    final mealHours = [
      7.5 + random.nextDouble() * 1.5,
      12.5 + random.nextDouble() * 1.5,
      18.5 + random.nextDouble() * 2,
    ];
    final peaks = [
      55 + random.nextDouble() * 80,
      40 + random.nextDouble() * 70,
      60 + random.nextDouble() * 140,
    ];
    final low = random.nextDouble() < 0.25 ? 3 + random.nextDouble() * 2 : null;
    final walk = random.nextDouble() < 0.5 ? 17 + random.nextDouble() : null;
    for (final (i, h) in mealHours.indexed) {
      meals.add(
        MealEntry(
          id: 'm$d-$i',
          time: day.add(Duration(minutes: (h * 60).round())),
          utcOffset: Duration.zero,
          title: 'Meal',
        ),
      );
    }
    if (walk != null) {
      activities.add(
        ActivityEntry(
          id: 'a$d',
          time: day.add(Duration(minutes: (walk * 60).round())),
          utcOffset: Duration.zero,
          kind: ActivityKind.walk,
          duration: const Duration(minutes: 40),
        ),
      );
    }
    var noise = 0.0;
    for (var m = 0; m < 1440; m += 5) {
      if (d == 20 && m >= 600 && m < 720) continue; // sensor gap
      final h = m / 60;
      noise = noise * 0.92 + (random.nextDouble() - 0.5) * 5;
      var g = 104 + 12 * math.exp(-math.pow(h - 6.5, 2) / 3);
      for (final (i, t) in mealHours.indexed) {
        final x = h - t;
        if (x > 0) {
          g +=
              peaks[i] * x * math.exp(1 - x) * (x < 4 ? 1 : math.exp(-(x - 4)));
        }
      }
      if (low != null) g -= 48 * math.exp(-math.pow(h - low, 2) / 0.35);
      if (walk != null && h > walk) {
        g -= 22 * math.exp(-math.pow(h - walk - 0.6, 2) / 0.4);
      }
      readings.add(
        GlucoseReading(
          time: day.add(Duration(minutes: m)),
          mgdl: math.max(42, g + noise),
          source: SourceId.libreLinkUp,
        ),
      );
    }
  }
  return InsightsData(
    series: GlucoseSeries(readings.where((r) => r.time.isBefore(now))),
    settings: AppSettings(unit: unit),
    meals: meals,
    activities: activities,
  );
}

Future<ReportFonts> fonts() async {
  pw.Font font(String file) => pw.Font.ttf(
    ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
  );
  return ReportFonts(
    font('Inter-Regular.ttf'),
    font('Inter-Medium.ttf'),
    font('Inter-SemiBold.ttf'),
  );
}

/// The [n] days with today, ending now.
TimeRange last(int n) {
  final today = DateTime(now.year, now.month, now.day);
  return TimeRange(DateTime(today.year, today.month, today.day - (n - 1)), now);
}

ClinicReport report(TimeRange period, {GlucoseUnit unit = GlucoseUnit.mgdl}) =>
    ClinicReport.compute(
      data: sampleData(unit: unit),
      period: period,
      now: now,
      sourceName: 'LibreLinkUp',
    );

int pageCount(List<int> bytes) =>
    RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;

void main() {
  late ReportFonts f;
  setUpAll(() async => f = await fonts());

  test(
    '14 days: three pages, every section, the name and the footer',
    () async {
      final texts = <String>[];
      final bytes = await buildReportPdf(
        report(last(14)),
        fonts: f,
        name: 'Jordan Lee',
        format: PdfPageFormat.letter,
        compress: false,
        onText: texts.add,
      );
      expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
      expect(pageCount(bytes), 3);
      final all = texts.join('\n');
      for (final s in [
        'Glucose report',
        'Jordan Lee  ·  Created 30 Nov 2026',
        '14 days: 17 to 30 Nov 2026',
        'LibreLinkUp  ·  mg/dL  ·  range 70 to 180 mg/dL',
        Templates.reportTirTitle,
        Templates.reportStatsTitle,
        Templates.reportPatternTitle,
        Templates.reportPartsTitle,
        Templates.reportDaysTitle,
        Templates.reportStretchTitle,
        Templates.reportTableTitle,
        Templates.reportMethodTitle,
        Templates.reportFooter,
        'Page 1 of 3',
        'Page 3 of 3',
        'Mon 30 Nov',
        '14 days',
      ]) {
        expect(all, contains(s));
      }
      final golden = File('test/goldens/report/report_pdf_14d.txt');
      if (autoUpdateGoldenFiles) golden.writeAsStringSync('$all\n');
      expect('$all\n', golden.readAsStringSync());
      _maybeWrite('report-14d.pdf', bytes);
    },
  );

  test('without a name the header has only the date', () async {
    final texts = <String>[];
    await buildReportPdf(
      report(last(7)),
      fonts: f,
      compress: false,
      onText: texts.add,
    );
    expect(texts, contains('Created 30 Nov 2026'));
    expect(texts.join(), isNot(contains('Jordan')));
  });

  test('90 days runs the table over more pages', () async {
    final bytes = await buildReportPdf(report(last(90)), fonts: f);
    expect(pageCount(bytes), greaterThan(3));
    _maybeWrite('report-90d.pdf', bytes);
  });

  test('mmol/L and A4', () async {
    final texts = <String>[];
    final bytes = await buildReportPdf(
      report(last(30), unit: GlucoseUnit.mmol),
      fonts: f,
      onText: texts.add,
    );
    expect(texts, contains('3.9 to 10.0'));
    expect(texts, contains('The last 14 days'));
    _maybeWrite('report-30d-mmol.pdf', bytes);
  });

  test('only the glyphs used are embedded, so the file stays small', () async {
    final bytes = await buildReportPdf(report(last(14)), fonts: f);
    expect(bytes.length, lessThan(400 * 1024));
  });

  test('page size follows the country', () {
    expect(reportPageFormat('US'), PdfPageFormat.letter);
    expect(reportPageFormat('ca'), PdfPageFormat.letter);
    expect(reportPageFormat('DE'), PdfPageFormat.a4);
    expect(reportPageFormat(null), PdfPageFormat.a4);
  });
}

/// Writes a sample PDF for a look by eye when STEADY_REPORT_DIR is set.
void _maybeWrite(String name, List<int> bytes) {
  final dir = Platform.environment['STEADY_REPORT_DIR'];
  if (dir == null) return;
  File('$dir/$name').writeAsBytesSync(bytes);
}
