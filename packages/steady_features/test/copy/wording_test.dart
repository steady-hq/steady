import 'dart:io';

import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

import 'samples.dart';

/// Everything the copy layer can produce from the samples, in both units.
List<String> renderEverything() {
  final out = <String>[];
  for (final copy in const [
    InsightCopy(),
    InsightCopy(Formats(unit: GlucoseUnit.mmol, use24h: false)),
  ]) {
    for (final m in [
      spikeMeal,
      bumpMeal,
      steadyMeal,
      pendingMeal,
      justLoggedMeal,
      noDataMeal,
    ]) {
      out
        ..add(copy.mealLabel(m))
        ..add(copy.meal(m, title: 'Lunch'));
    }
    out
      ..add(copy.unloggedRise(sampleRise))
      ..add(copy.unloggedRiseAction)
      ..add(copy.scoreTitle)
      ..add(copy.scoreUnavailable)
      ..add(copy.earlyEstimate)
      ..add(copy.footer);
    for (final s in [scoreWithMeals, scoreNoMeals]) {
      for (final p in copy.scoreParts(s)) {
        out.addAll([p.label, p.value, ?p.note]);
      }
    }
    for (final i in <Insight>[
      weekInsight,
      dayPartInsight,
      nightPartInsight,
      sameMealInsight,
      activityInsight,
    ]) {
      final text = copy.insight(i);
      out.addAll([text.title, text.body]);
    }
    for (final section in copy.methodology()) {
      out.addAll([section.title, section.body]);
    }
  }
  return out;
}

void main() {
  group('the guard itself', () {
    test('rejects the examples the product plan rules out', () {
      for (final bad in [
        'Pasta is bad for you',
        'Take a walk to lower your glucose',
        'Dangerous low, eat 15 g of carbs',
        'Your A1C is 6.8%',
        'You are prediabetic',
        'Made for people with type 2 diabetes',
        'For patients on a CGM',
        'You should log more meals',
        'Great job, that was a healthy lunch',
        'Talk to your doctor about your insulin dose',
        'This treatment prevents spikes',
        'Your glucose is too high',
        'Avoid rice',
        'Walking lowers glucose',
        'This could be a sign of hyperglycemia',
        'Normal glucose is under 140',
        'Risk of a low tonight',
      ]) {
        expect(findForbiddenWording(bad), isNotEmpty, reason: bad);
      }
    });

    test('accepts the wording the product plan asks for', () {
      for (final ok in [
        'After lunch at 12:30 you rose 62 mg/dL and were back near 110 by '
            '14:40.',
        'On days with activity after dinner, the evening peak was 25 mg/dL '
            'lower on average.',
        'Below 70 mg/dL since 03:10.',
        'GMI 6.8%: an estimate from sensor data, not a lab test.',
        'At least 3 entries on the latest days.',
      ]) {
        expect(findForbiddenWording(ok), isEmpty, reason: ok);
      }
    });

    test('matches at the start of a word only', () {
      expect(findForbiddenWording('the latest entries'), isEmpty);
      expect(findForbiddenWording('badge'), ['bad']);
      expect(findForbiddenWording('TREATMENT'), ['treat']);
    });
  });

  test('no template holds an instruction, judgement or treatment word', () {
    for (final template in Templates.all) {
      expect(findForbiddenWording(template), isEmpty, reason: template);
    }
  });

  test('Templates.all lists every template in the file', () {
    final source = File('lib/src/copy/templates.dart').readAsStringSync();
    final declared = RegExp(r'static const (\w+) =')
        .allMatches(source)
        .map((m) => m[1]!)
        .where((n) => n != 'all')
        .toSet();
    final listSource = source.substring(source.indexOf('static const all'));
    final listed = RegExp(r'^\s+(\w+),$', multiLine: true)
        .allMatches(listSource.substring(0, listSource.indexOf('];')))
        .map((m) => m[1]!)
        .toSet();
    expect(declared, isNotEmpty);
    expect(listed, declared);
  });

  test('nothing the copy layer renders holds a forbidden word', () {
    final rendered = renderEverything();
    expect(rendered.length, greaterThan(100));
    for (final text in rendered) {
      expect(findForbiddenWording(text), isEmpty, reason: text);
    }
  });

  test('every placeholder is filled in everything rendered', () {
    for (final text in renderEverything()) {
      expect(text, isNot(contains('{')), reason: text);
      expect(text, isNot(contains('}')), reason: text);
      expect(text.trim(), isNotEmpty);
    }
  });

  test('fill refuses a missing or an unused value', () {
    expect(fill('{a} and {b}', {'a': '1', 'b': '2'}), '1 and 2');
    expect(fill('plain'), 'plain');
    expect(() => fill('{a} and {b}', {'a': '1'}), throwsArgumentError);
    expect(() => fill('{a}', {'a': '1', 'b': '2'}), throwsArgumentError);
  });

  test('the footer carries the not-medical-advice line', () {
    expect(const InsightCopy().footer, contains('not medical advice'));
    expect(const InsightCopy().footer, contains('care team'));
  });
}
