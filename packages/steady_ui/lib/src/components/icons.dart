import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../models/ui_models.dart';
import '../theme.dart';

/// Thin stroke glyphs drawn in code, so no icon font is needed.
enum SteadyGlyph {
  today,
  history,
  insights,
  learn,
  settings,
  shield,
  heart,
  plus,
  chevronLeft,
  chevronRight,
  check,
  close,
  warning,
  arrowRight,
  arrowUp,
  arrowDown,
  info,
  moon,

  /// The system share mark: a tray with an arrow out of it.
  share,
}

/// A stroke icon. Decorative by default; pass [semanticLabel] to expose it.
class SteadyIcon extends StatelessWidget {
  const SteadyIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color,
    this.strokeWidth = 1.6,
    this.semanticLabel,
  });

  final SteadyGlyph glyph;
  final double size;
  final Color? color;
  final double strokeWidth;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      size: Size.square(size),
      painter: _GlyphPainter(
        glyph,
        color ?? context.steady.colors.labelPrimary,
        strokeWidth,
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: paint);
    return Semantics(label: semanticLabel, image: true, child: paint);
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final SteadyGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas.scale(s);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth / s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    switch (glyph) {
      case SteadyGlyph.today:
        path
          ..moveTo(2, 15)
          ..cubicTo(5, 15, 6, 7, 9, 7)
          ..cubicTo(12, 7, 12, 17, 15, 17)
          ..cubicTo(18, 17, 19, 11, 22, 11);
      case SteadyGlyph.history:
        path
          ..addRRect(RRect.fromLTRBR(4, 5, 20, 20, const Radius.circular(3)))
          ..moveTo(4, 10)
          ..lineTo(20, 10)
          ..moveTo(9, 3)
          ..lineTo(9, 7)
          ..moveTo(15, 3)
          ..lineTo(15, 7);
      case SteadyGlyph.insights:
        for (final (x, top) in [
          (5.0, 13.0),
          (10.0, 6.0),
          (15.0, 12.0),
          (20.0, 9.0),
        ]) {
          path
            ..moveTo(x, 20)
            ..lineTo(x, top);
        }
      case SteadyGlyph.learn:
        path
          ..moveTo(12, 6.5)
          ..cubicTo(10, 5, 7, 4.5, 4, 5)
          ..lineTo(4, 18)
          ..cubicTo(7, 17.5, 10, 18, 12, 19.5)
          ..moveTo(12, 6.5)
          ..cubicTo(14, 5, 17, 4.5, 20, 5)
          ..lineTo(20, 18)
          ..cubicTo(17, 17.5, 14, 18, 12, 19.5)
          ..lineTo(12, 6.5);
      case SteadyGlyph.settings:
        // Three sliders, each with its knob.
        for (final (y, knob) in [(6.5, 15.0), (12.0, 8.5), (17.5, 13.0)]) {
          path
            ..moveTo(4, y)
            ..lineTo(knob - 2.2, y)
            ..moveTo(knob + 2.2, y)
            ..lineTo(20, y)
            ..addOval(Rect.fromCircle(center: Offset(knob, y), radius: 2.2));
        }
      case SteadyGlyph.shield:
        path
          ..moveTo(12, 3.5)
          ..lineTo(19, 6)
          ..lineTo(19, 11.5)
          ..cubicTo(19, 16, 16, 19, 12, 20.5)
          ..cubicTo(8, 19, 5, 16, 5, 11.5)
          ..lineTo(5, 6)
          ..close();
      case SteadyGlyph.heart:
        path
          ..moveTo(12, 19.5)
          ..cubicTo(6, 15.5, 3.5, 12.5, 3.5, 9.2)
          ..cubicTo(3.5, 6.6, 5.5, 4.8, 7.8, 4.8)
          ..cubicTo(9.5, 4.8, 11, 5.7, 12, 7.2)
          ..cubicTo(13, 5.7, 14.5, 4.8, 16.2, 4.8)
          ..cubicTo(18.5, 4.8, 20.5, 6.6, 20.5, 9.2)
          ..cubicTo(20.5, 12.5, 18, 15.5, 12, 19.5);
      case SteadyGlyph.plus:
        path
          ..moveTo(12, 4)
          ..lineTo(12, 20)
          ..moveTo(4, 12)
          ..lineTo(20, 12);
      case SteadyGlyph.chevronLeft:
        path
          ..moveTo(15, 4)
          ..lineTo(8, 12)
          ..lineTo(15, 20);
      case SteadyGlyph.chevronRight:
        path
          ..moveTo(9, 4)
          ..lineTo(16, 12)
          ..lineTo(9, 20);
      case SteadyGlyph.check:
        path
          ..moveTo(4, 12.5)
          ..lineTo(9, 17.5)
          ..lineTo(20, 6.5);
      case SteadyGlyph.close:
        path
          ..moveTo(6, 6)
          ..lineTo(18, 18)
          ..moveTo(18, 6)
          ..lineTo(6, 18);
      case SteadyGlyph.warning:
        path
          ..moveTo(12, 4)
          ..lineTo(21, 20)
          ..lineTo(3, 20)
          ..close()
          ..moveTo(12, 10)
          ..lineTo(12, 14)
          ..moveTo(12, 17)
          ..lineTo(12, 17.5);
      case SteadyGlyph.arrowRight:
        path
          ..moveTo(5, 12)
          ..lineTo(19, 12)
          ..moveTo(14, 7)
          ..lineTo(19, 12)
          ..lineTo(14, 17);
      case SteadyGlyph.arrowUp:
        path
          ..moveTo(12, 19)
          ..lineTo(12, 5)
          ..moveTo(7, 10)
          ..lineTo(12, 5)
          ..lineTo(17, 10);
      case SteadyGlyph.arrowDown:
        path
          ..moveTo(12, 5)
          ..lineTo(12, 19)
          ..moveTo(7, 14)
          ..lineTo(12, 19)
          ..lineTo(17, 14);
      case SteadyGlyph.share:
        path
          ..moveTo(8.5, 9.5)
          ..lineTo(6, 9.5)
          ..lineTo(6, 20)
          ..lineTo(18, 20)
          ..lineTo(18, 9.5)
          ..lineTo(15.5, 9.5)
          ..moveTo(12, 3.5)
          ..lineTo(12, 14)
          ..moveTo(8.5, 7)
          ..lineTo(12, 3.5)
          ..lineTo(15.5, 7);
      case SteadyGlyph.info:
        path
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 9))
          ..moveTo(12, 11)
          ..lineTo(12, 16.5)
          ..moveTo(12, 7.6)
          ..lineTo(12, 7.8);
      case SteadyGlyph.moon:
        path
          ..moveTo(19.5, 14.5)
          ..cubicTo(15, 16.5, 8.5, 13.5, 9.5, 4.5)
          ..cubicTo(5.5, 5.8, 3.8, 9.5, 4.5, 13)
          ..cubicTo(5.5, 18, 11, 21, 15.5, 19)
          ..cubicTo(17.2, 18.2, 18.7, 16.6, 19.5, 14.5)
          ..close();
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

/// Trend arrow: steady points right, rising tilts up, rising fast points up.
/// Decorative; the readout carries the spoken trend label.
class TrendArrowIcon extends StatelessWidget {
  const TrendArrowIcon(this.trend, {super.key, this.size = 14, this.color});

  final TrendArrow trend;
  final double size;
  final Color? color;

  static double? angleOf(TrendArrow t) => switch (t) {
    TrendArrow.risingFast => -math.pi / 2,
    TrendArrow.rising => -math.pi / 4,
    TrendArrow.steady => 0,
    TrendArrow.falling => math.pi / 4,
    TrendArrow.fallingFast => math.pi / 2,
    TrendArrow.unknown => null,
  };

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.steady.colors.labelPrimary;
    final angle = angleOf(trend);
    if (angle == null) {
      return ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: Container(width: size * 0.6, height: 1.8, color: c),
          ),
        ),
      );
    }
    return Transform.rotate(
      angle: angle,
      child: SteadyIcon(
        SteadyGlyph.arrowRight,
        size: size,
        color: c,
        strokeWidth: 1.8,
      ),
    );
  }
}
