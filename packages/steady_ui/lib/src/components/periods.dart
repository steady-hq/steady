import 'package:cupertino_ui/cupertino_ui.dart';

import '../models/ui_models.dart';
import '../theme.dart';
import 'icons.dart';
import 'pressable.dart';

/// Which way a figure moved against the period before.
enum ChangeDirection { up, down, same }

/// One line under a big figure: an arrow and "Up 4 points from last week
/// (70%)". Up is drawn in the in-range colour; down and same stay grey,
/// so a lower week reads as information, not as an alarm.
class ChangeLine extends StatelessWidget {
  const ChangeLine(this.text, {super.key, required this.direction});

  final String text;
  final ChangeDirection direction;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final glyph = switch (direction) {
      ChangeDirection.up => SteadyGlyph.arrowUp,
      ChangeDirection.down => SteadyGlyph.arrowDown,
      ChangeDirection.same => null,
    };
    final accent = direction == ChangeDirection.up
        ? c.inRangeAccent
        : c.labelSecondary;
    return Semantics(
      container: true,
      label: text,
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (glyph != null) ...[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: SteadyIcon(
                  glyph,
                  size: 14,
                  strokeWidth: 2.4,
                  color: accent,
                ),
              ),
              SizedBox(width: t.space.xs + 2),
            ],
            Expanded(
              child: Text(
                text,
                style: t.type.subhead.copyWith(color: c.labelSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One bar of [WeekBars].
@immutable
class WeekBarData {
  const WeekBarData({
    required this.value,
    required this.fraction,
    required this.label,
    required this.semanticLabel,
    this.current = false,
  });

  /// Shown above the bar, e.g. "74", or "–".
  final String value;

  /// 0 to 1 for the bar's height; null draws no bar.
  final double? fraction;

  /// Under the bar, e.g. "7 Sep"; empty to leave room for neighbours.
  final String label;
  final String semanticLabel;

  /// The period still running: drawn at full colour, its value bolder.
  final bool current;
}

/// A row of thin bars, one a week, from a zero baseline, each a button
/// that opens its week. Built for about thirteen bars on a phone.
class WeekBars extends StatelessWidget {
  const WeekBars({
    super.key,
    required this.bars,
    required this.onTap,
    this.barKeys,
    this.tapHint,
    this.barHeight = 96,
  });

  final List<WeekBarData> bars;
  final ValueChanged<int> onTap;
  final List<Key>? barKeys;

  /// Appended to each bar's semantic label, e.g. "Opens that week".
  final String? tapHint;

  /// Height of a full (100%) bar.
  final double barHeight;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final small = t.type.micro.copyWith(letterSpacing: 0);
    final color = c.forBandAmount(GlucoseBand.inRange);
    Widget bar(int i) {
      final b = bars[i];
      final h = b.fraction == null
          ? 0.0
          : (b.fraction!.clamp(0, 1) * barHeight).clamp(2.0, barHeight);
      return Pressable(
        key: barKeys?[i],
        minSize: 0,
        onTap: () => onTap(i),
        semanticLabel: [b.semanticLabel, ?tapHint].join('. '),
        excludeChildSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Every value at the same size and baseline; a week without
            // readings shows none (its label says so to VoiceOver).
            Text(
              b.fraction == null ? '' : b.value,
              textAlign: TextAlign.center,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: small.copyWith(
                color: b.current ? c.labelPrimary : c.labelSecondary,
                fontWeight: b.current ? FontWeight.w600 : null,
              ),
            ),
            SizedBox(height: t.space.xs),
            Container(
              height: b.fraction == null ? 1 : h,
              decoration: BoxDecoration(
                color: b.fraction == null
                    ? c.separator
                    : b.current
                    ? color
                    : color.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      );
    }

    final gap = t.space.xs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Bars stand on one baseline; the row is as tall as the tallest
        // bar with its value, up to a full bar.
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: barHeight),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < bars.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(child: bar(i)),
              ],
            ],
          ),
        ),
        SizedBox(height: t.space.xs + 2),
        // Labels may be wider than a bar: they sit on their own row, left
        // aligned under their bar, and run over the empty neighbours.
        ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, box) {
              final w = (box.maxWidth - gap * (bars.length - 1)) / bars.length;
              final style = small.copyWith(color: c.labelTertiary);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // Gives the row the height of one line of labels.
                  Opacity(opacity: 0, child: Text(' ', style: style)),
                  for (var i = 0; i < bars.length; i++)
                    if (bars[i].label.isNotEmpty)
                      Positioned(
                        left: i == bars.length - 1 ? null : i * (w + gap),
                        right: i == bars.length - 1 ? 0 : null,
                        top: 0,
                        child: Text(
                          bars[i].label,
                          maxLines: 1,
                          softWrap: false,
                          style: style,
                        ),
                      ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
