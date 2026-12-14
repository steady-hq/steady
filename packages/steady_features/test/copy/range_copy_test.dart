import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:test/test.dart';

void main() {
  const mg = RangeCopy();
  const mmol = RangeCopy(Formats(unit: GlucoseUnit.mmol));

  test('standard goals, in both units', () {
    final lines = mg.goals(RangePreset.standard, TargetRange.standard);
    expect(
      [for (final l in lines) '${l.label}: ${l.value}'],
      [
        'From 70 to 180 mg/dL: over 70%',
        'Below 70 mg/dL: under 4%',
        'Below 54 mg/dL: under 1%',
        'Above 180 mg/dL: under 25%',
        'Above 250 mg/dL: under 5%',
      ],
    );
    expect(
      mmol.goals(RangePreset.standard, TargetRange.standard).first.label,
      'From 3.9 to 10.0 mmol/L',
    );
  });

  test('older adults goals', () {
    final lines = mg.goals(RangePreset.olderOrHighRisk, TargetRange.standard);
    expect(
      [for (final l in lines) '${l.label}: ${l.value}'],
      [
        'From 70 to 180 mg/dL: over 50%',
        'Below 70 mg/dL: under 1%',
        'Above 250 mg/dL: under 10%',
      ],
    );
  });

  test('tight and custom have no goals', () {
    expect(mg.goals(RangePreset.tight, RangePreset.tight.range!), isEmpty);
    expect(mg.goals(RangePreset.custom, TargetRange.standard), isEmpty);
    expect(mg.inRangeGoal(RangePreset.tight), isNull);
  });

  test('summaries show the limits', () {
    expect(
      mg.summary(RangePreset.tight, TargetRange.standard),
      startsWith('70 to 140 mg/dL.'),
    );
    expect(
      mg.summary(RangePreset.custom, const TargetRange(low: 80, high: 160)),
      '80 to 160 mg/dL. Your own limits.',
    );
  });

  test('no instruction, judgement or treatment words', () {
    final all = <String>[
      for (final p in RangePreset.values) ...[
        RangeCopy.name(p),
        mg.summary(p, TargetRange.standard),
        RangeCopy.source(p),
        ?mg.inRangeGoal(p),
        for (final l in mg.goals(p, TargetRange.standard)) ...[
          l.label,
          l.value,
        ],
      ],
    ];
    for (final text in all) {
      expect(findForbiddenWording(text), isEmpty, reason: text);
    }
  });

  test('the detail behind the (i): each preset, links, no advice', () {
    final d = mg.detail();
    expect(d.title, 'Where these ranges come from');
    final text = d.paragraphs.join(' ');
    expect(text, contains('70 to 180 mg/dL'));
    expect(text, contains('70 to 140 mg/dL'));
    expect(text, contains('over 50% in range'));
    expect(text, isNot(matches(RegExp(r'\b(should|must)\b'))));
    expect(
      [for (final l in d.links) l.url],
      [
        RangeCopy.consensusUrl,
        RangeCopy.shahUrl,
        RangeCopy.medlinePlusGlucoseUrl,
      ],
    );
    for (final l in d.links) {
      expect(l.url, startsWith('https://'));
    }
    expect(mmol.detail().paragraphs[1], contains('3.9 to 10.0 mmol/L'));
  });
}
