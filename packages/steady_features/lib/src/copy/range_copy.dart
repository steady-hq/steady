import 'package:steady_core/steady_core.dart';

import 'formats.dart';

/// A link under a longer text: what it is and where it goes.
typedef SourceLinkLine = ({String label, String url});

/// The longer text behind the (i) on the target range screen.
typedef RangeDetail = ({
  String title,
  List<String> paragraphs,
  List<SourceLinkLine> links,
});

/// One published goal, e.g. label "Below 70" and value "under 4%".
typedef RangeGoalLine = ({String label, String value});

/// Text for the target range presets: names, what each one is, the goals
/// that come with it and where it is from. Descriptive only: it says what
/// a source published, never which range a person should pick.
final class RangeCopy {
  const RangeCopy([this._f = const Formats()]);

  final Formats _f;

  static const consensusSource =
      'International consensus on CGM time in range (Battelino et al., '
      '2019).';
  static const shahSource =
      'Shah et al., J Clin Endocrinol Metab 2019: 153 adults with typical '
      'glucose '
      'wearing a CGM spent a median of 96% of the day from 70 to 140 mg/dL.';

  static String name(RangePreset p) => switch (p) {
    RangePreset.standard => 'Standard',
    RangePreset.olderOrHighRisk => 'Older adults',
    RangePreset.tight => 'Tight',
    RangePreset.custom => 'Custom',
  };

  /// One line on what the preset is, with its limits.
  String summary(RangePreset p, TargetRange current) => switch (p) {
    RangePreset.standard =>
      '${_span(p.range!)}. The consensus range for reading CGM data in most '
          'adults.',
    RangePreset.olderOrHighRisk =>
      '${_span(p.range!)}. The same consensus, with goals that allow less '
          'time below range, for older adults or people more prone to lows.',
    RangePreset.tight =>
      '${_span(p.range!)}. Where adults with typical glucose spent most of the '
          'day. A reference, not a published goal.',
    RangePreset.custom => '${_span(current)}. Your own limits.',
  };

  /// Where the preset comes from, shown under its goals.
  static String source(RangePreset p) => switch (p) {
    RangePreset.standard || RangePreset.olderOrHighRisk => consensusSource,
    RangePreset.tight => shahSource,
    RangePreset.custom =>
      'There are no published goals for a custom range. Steady uses your '
          'limits everywhere it shows time in range.',
  };

  /// The preset's goals, one line each, using [range]'s limits. Empty when
  /// the preset has none.
  List<RangeGoalLine> goals(RangePreset p, TargetRange range) {
    final g = p.goals;
    if (g == null) return const [];
    String under(double f) => 'under ${_f.percent(f)}';
    return [
      (
        label: 'From ${_f.span(range.low, range.high)}',
        value: 'over ${_f.percent(g.inRangeOver)}',
      ),
      if (g.belowUnder case final f?)
        (label: 'Below ${_f.glucose(range.low)}', value: under(f)),
      if (g.veryLowUnder case final f?)
        (label: 'Below ${_f.glucose(range.veryLow)}', value: under(f)),
      if (g.aboveUnder case final f?)
        (label: 'Above ${_f.glucose(range.high)}', value: under(f)),
      if (g.veryHighUnder case final f?)
        (label: 'Above ${_f.glucose(range.veryHigh)}', value: under(f)),
    ];
  }

  /// "Consensus goal: over 70%", for the time in range figure; null when
  /// the preset has no goals.
  String? inRangeGoal(RangePreset p) {
    final g = p.goals;
    if (g == null) return null;
    return 'Published goal for this range: over ${_f.percent(g.inRangeOver)}';
  }

  String _span(TargetRange r) => _f.span(r.low, r.high);

  /// Where the presets come from, in more words, with links to the
  /// publications. Says what was published, never which range to pick.
  RangeDetail detail() {
    final standard = RangePreset.standard.range!;
    final tight = RangePreset.tight.range!;
    return (
      title: 'Where these ranges come from',
      paragraphs: [
        'A target range is the band your readings are counted against. '
            'Steady uses it for time in range, the band on the chart, rises '
            'and the day score.',
        'Standard, ${_span(standard)}, is from an international consensus '
            'on reading CGM data, published in 2019. For most adults it gives '
            'goals of over 70% of the day '
            'in range, under 4% below ${_f.glucose(standard.low)} and under '
            '1% below ${_f.glucose(standard.veryLow)}.',
        'Older adults keeps the same limits. The same consensus gives goals '
            'for people more prone to lows: over 50% in range, under 1% '
            'below ${_f.glucose(standard.low)} and under 10% above '
            '${_f.glucose(standard.veryHigh)}.',
        'Tight, ${_span(tight)}, is a reference, not a goal. In a 2019 '
            'study, 153 adults with typical glucose wore a CGM and spent a median '
            'of 96% of the day in that band.',
        'Custom uses limits you set. A care team can help choose them.',
      ],
      links: const [
        (
          label:
              'International consensus on time in range (Battelino et al., '
              '2019)',
          url: consensusUrl,
        ),
        (
          label:
              'CGM in adults with typical glucose (Shah et al., J Clin '
              'Endocrinol Metab 2019)',
          url: shahUrl,
        ),
        (label: 'Blood Glucose (MedlinePlus)', url: medlinePlusGlucoseUrl),
      ],
    );
  }

  static const consensusUrl =
      'https://pmc.ncbi.nlm.nih.gov/articles/PMC6973648/';
  static const shahUrl = 'https://doi.org/10.1210/jc.2018-02763';
  static const medlinePlusGlucoseUrl =
      'https://medlineplus.gov/bloodglucose.html';
}
