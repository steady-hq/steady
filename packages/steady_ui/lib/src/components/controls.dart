import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens/typography.dart';
import 'icons.dart';
import 'pressable.dart';

class SegmentOption<T> {
  const SegmentOption(this.value, this.label);

  final T value;
  final String label;
}

/// iOS-style segmented control, drawn the same on both platforms.
class SegmentedPicker<T> extends StatelessWidget {
  const SegmentedPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.semanticLabel,
  });

  final List<SegmentOption<T>> options;
  final T selected;
  final ValueChanged<T>? onChanged;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    // Segment labels grow with the text size up to a point, and the track
    // grows with them; a label that still does not fit shrinks a little
    // rather than being cut.
    final scaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: SteadyType.controlMaxScale);
    final style = t.type.footnote;
    final line = scaler.scale(style.fontSize ?? 13) * (style.height ?? 1.2);
    final height = line + 14 > t.radii.segmentedHeight
        ? line + 14
        : t.radii.segmentedHeight;
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: Container(
          height: height,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: c.fillControl,
            borderRadius: BorderRadius.circular(t.radii.segmentedTrack),
          ),
          child: Row(
            children: [
              for (final o in options)
                Expanded(
                  child: Pressable(
                    minSize: 0,
                    selected: o.value == selected,
                    onTap: onChanged == null ? null : () => onChanged!(o.value),
                    child: AnimatedContainer(
                      duration: t.motion.fast,
                      curve: t.motion.fastCurve,
                      alignment: Alignment.center,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: BoxDecoration(
                        color: o.value == selected
                            ? c.fillSelected
                            : const Color(0x00000000),
                        borderRadius: BorderRadius.circular(t.radii.segment),
                        boxShadow: o.value == selected
                            ? [
                                BoxShadow(
                                  color: c.selectedShadow,
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            o.label,
                            maxLines: 1,
                            textScaler: scaler,
                            // As iOS: the selected segment semibold, the
                            // others a step lighter.
                            style: style.copyWith(
                              fontWeight: o.value == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: c.labelPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filled tint button, 50 tall.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final enabled = onPressed != null && !loading;
    return Pressable(
      onTap: enabled ? onPressed : null,
      semanticLabel: label,
      excludeChildSemantics: true,
      // Disabled: grey fill and tertiary text, as iOS draws it. The label
      // stays easy to read; the missing tint is what says "not yet".
      // At least 50 tall; with very large text it grows and the label
      // wraps instead of being cut.
      child: Container(
        constraints: BoxConstraints(minHeight: t.radii.buttonHeight),
        padding: EdgeInsets.symmetric(horizontal: t.space.l, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: onPressed == null ? c.fillControl : c.tint,
          borderRadius: BorderRadius.circular(t.radii.button),
        ),
        child: loading
            ? CupertinoActivityIndicator(color: c.onTint)
            : Text(
                label,
                textAlign: TextAlign.center,
                style: t.type.headline.copyWith(
                  color: onPressed == null ? c.labelTertiary : c.onTint,
                ),
              ),
      ),
    );
  }
}

/// Text button in tint, for nav bars and inline actions.
class PlainButton extends StatelessWidget {
  const PlainButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
    this.leading,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool emphasized;

  /// A glyph before the label, e.g. the chevron of a Back button.
  final SteadyGlyph? leading;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final style = emphasized ? t.type.headline : t.type.body;
    final color = onPressed == null ? t.colors.labelTertiary : t.colors.tint;
    final text = Text(label, style: style.copyWith(color: color));
    return Pressable(
      onTap: onPressed,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Center(
        widthFactor: 1,
        child: leading == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SteadyIcon(leading!, size: 18, color: color, strokeWidth: 2),
                  const SizedBox(width: 2),
                  text,
                ],
              ),
      ),
    );
  }
}

/// Icon-only button: a neutral glyph on a small round glass fill, the
/// way iOS draws bar buttons, inside a 44x44 tap target. [semanticLabel]
/// is required.
class SteadyIconButton extends StatelessWidget {
  const SteadyIconButton({
    super.key,
    required this.glyph,
    required this.semanticLabel,
    required this.onPressed,
    this.size = 18,
    this.strokeWidth = 2,
    this.diameter = 34,
  });

  final SteadyGlyph glyph;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final double size;
  final double strokeWidth;

  /// The round fill behind the glyph.
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final c = context.steady.colors;
    return Pressable(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          // Disabled: the glyph alone, in a quieter grey that is still
          // easy to see, so a row with one live and one dead arrow does not
          // read as broken.
          child: Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: onPressed == null ? null : c.fillControl,
              shape: BoxShape.circle,
            ),
            child: SteadyIcon(
              glyph,
              size: size,
              color: onPressed == null ? c.labelTertiary : c.labelPrimary,
              strokeWidth: strokeWidth,
            ),
          ),
        ),
      ),
    );
  }
}

/// The back button of a pushed screen: a chevron in a round glass fill.
class NavBackButton extends StatelessWidget {
  const NavBackButton({
    super.key,
    required this.onPressed,
    this.semanticLabel = 'Back',
  });

  final VoidCallback onPressed;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => SteadyIconButton(
    glyph: SteadyGlyph.chevronLeft,
    semanticLabel: semanticLabel,
    onPressed: onPressed,
    size: 17,
    strokeWidth: 2.2,
  );
}

/// A short text action in a capsule of glass fill, e.g. "Now".
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Pressable(
      onTap: onPressed,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Center(
        widthFactor: 1,
        child: Container(
          height: 30,
          padding: EdgeInsets.symmetric(horizontal: t.space.m),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.fillControl,
            borderRadius: BorderRadius.circular(15),
          ),
          child: Text(
            label,
            style: t.type.subheadEmphasis.copyWith(color: c.labelPrimary),
          ),
        ),
      ),
    );
  }
}

/// A small (i) that opens more about the text next to it.
class InfoButton extends StatelessWidget {
  const InfoButton({
    super.key,
    required this.onPressed,
    required this.semanticLabel,
  });

  final VoidCallback onPressed;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onPressed,
    semanticLabel: semanticLabel,
    child: SizedBox.square(
      dimension: 44,
      child: Center(
        child: SteadyIcon(
          SteadyGlyph.info,
          size: 20,
          strokeWidth: 1.6,
          color: context.steady.colors.labelSecondary,
        ),
      ),
    ),
  );
}

/// Pill tag. Selected tags are inverted.
class ChipTag extends StatelessWidget {
  const ChipTag({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Pressable(
      onTap: onTap,
      selected: selected,
      minSize: 0,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Container(
        height: 32,
        padding: EdgeInsets.symmetric(horizontal: t.space.m + 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.labelPrimary : const Color(0x00000000),
          borderRadius: BorderRadius.circular(t.radii.chip),
          border: selected
              ? null
              : Border.all(color: c.separator, width: t.radii.hairline),
        ),
        child: Text(
          label,
          style: t.type.subheadEmphasis.copyWith(
            color: selected ? c.background : c.labelPrimary,
          ),
        ),
      ),
    );
  }
}

/// Minus / plus pair for a grouped row.
class StepperControl extends StatelessWidget {
  const StepperControl({
    super.key,
    required this.onDecrement,
    required this.onIncrement,
    required this.decrementLabel,
    required this.incrementLabel,
  });

  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final String decrementLabel;
  final String incrementLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    Widget half(String glyph, String label, VoidCallback? cb) => Pressable(
      onTap: cb,
      semanticLabel: label,
      excludeChildSemantics: true,
      minSize: 32,
      child: SizedBox(
        width: 46,
        height: 32,
        child: Center(
          child: Text(
            glyph,
            style: t.type.title2.copyWith(
              fontWeight: FontWeight.w400,
              color: cb == null ? c.labelTertiary : c.labelPrimary,
            ),
          ),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: c.fillControl,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          half('−', decrementLabel, onDecrement),
          Container(width: t.radii.hairline, height: 20, color: c.separator),
          half('+', incrementLabel, onIncrement),
        ],
      ),
    );
  }
}

/// Small filled chip showing a time or date value, e.g. "Now, 15:20".
class TimeValueChip extends StatelessWidget {
  const TimeValueChip({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return Pressable(
      onTap: onTap,
      minSize: 32,
      semanticLabel: semanticLabel ?? label,
      excludeChildSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.space.s + 2, vertical: 6),
        decoration: BoxDecoration(
          color: t.colors.fillControl,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: t.type.subhead.copyWith(color: t.colors.labelPrimary),
        ),
      ),
    );
  }
}
