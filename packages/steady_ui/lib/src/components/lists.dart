import 'package:cupertino_ui/cupertino_ui.dart';

import '../models/ui_models.dart';
import '../theme.dart';
import 'icons.dart';
import 'pressable.dart';

/// Upper-case caption above a group of rows.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.inset = 0});

  final String text;

  /// Left inset; 16 above an inset grouped list.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.only(
          top: t.space.xl,
          bottom: t.space.xs + 2,
          left: inset,
        ),
        child: Text(
          text.toUpperCase(),
          style: t.type.caption.copyWith(color: t.colors.labelTertiary),
        ),
      ),
    );
  }
}

BorderSide _hair(BuildContext context) => BorderSide(
  color: context.steady.colors.separator,
  width: context.steady.radii.hairline,
);

/// Two to four values in a row, split by hairlines. With [onTileTap] each
/// tile is a button (e.g. to explain the metric) and gets [tileKeys].
class MetricStrip extends StatelessWidget {
  const MetricStrip({
    super.key,
    required this.tiles,
    this.onTileTap,
    this.tileKeys,
    this.tapHint,
    this.framed = true,
  });

  /// False inside a panel, which frames it: no hairlines above and below.
  final bool framed;

  final List<MetricTile> tiles;
  final ValueChanged<int>? onTileTap;
  final List<Key>? tileKeys;

  /// Appended to each tile's semantic label when tappable, e.g.
  /// "What is this?".
  final String? tapHint;

  /// Text scale from which four tiles go two to a row, so each value keeps
  /// its unit and each label its size.
  static const wrapAtTextScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final hair = _hair(context);
    final perRow =
        tiles.length == 4 &&
            MediaQuery.textScalerOf(context).scale(10) / 10 >= wrapAtTextScale
        ? 2
        : tiles.length;
    Widget tile(int i) {
      final first = i % perRow == 0, last = i % perRow == perRow - 1;
      return _tappable(
        i,
        [
          '${tiles[i].label}: ${tiles[i].value}${tiles[i].suffix ?? ''}',
          ?tiles[i].note,
        ].join(', '),
        Container(
          padding: EdgeInsets.fromLTRB(
            first ? 0 : t.space.m,
            t.space.m,
            last ? 0 : t.space.s,
            t.space.m,
          ),
          decoration: BoxDecoration(
            border: Border(
              left: first ? BorderSide.none : hair,
              top: i >= perRow ? hair : BorderSide.none,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Value and unit stay together: shrink a little, never cut.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    text: tiles[i].value,
                    children: [
                      if (tiles[i].suffix != null)
                        TextSpan(
                          text: tiles[i].suffix,
                          style: t.type.footnote.copyWith(
                            color: c.labelTertiary,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  style: t.type.statValue.copyWith(color: c.labelPrimary),
                ),
              ),
              SizedBox(height: t.space.xs),
              // A long label shrinks a little rather than being cut.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  tiles[i].label.toUpperCase(),
                  maxLines: 1,
                  style: t.type.micro.copyWith(color: c.labelTertiary),
                ),
              ),
              if (tiles[i].note case final note?) ...[
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    note,
                    maxLines: 1,
                    style: t.type.micro.copyWith(
                      letterSpacing: 0,
                      color: c.labelSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: framed ? Border(top: hair, bottom: hair) : null,
      ),
      child: Column(
        children: [
          for (var r = 0; r < tiles.length; r += perRow)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = r; i < r + perRow && i < tiles.length; i++)
                    Expanded(child: tile(i)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tappable(int i, String label, Widget child) {
    if (onTileTap == null) {
      return Semantics(
        container: true,
        label: label,
        child: ExcludeSemantics(child: child),
      );
    }
    return Pressable(
      key: tileKeys?[i],
      minSize: 0,
      onTap: () => onTileTap!(i),
      semanticLabel: [label, ?tapHint].join('. '),
      excludeChildSemantics: true,
      child: child,
    );
  }
}

/// A meal, activity or note in a day: time, dot, title, subtitle, delta.
class MomentListRow extends StatelessWidget {
  const MomentListRow({
    super.key,
    required this.moment,
    this.onTap,
    this.framed = true,
  });

  /// False inside a panel, which draws the lines between rows.
  final bool framed;

  final MomentRow moment;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final m = moment;
    final flagged = m.band != null && m.band != GlucoseBand.inRange;
    final dot = switch (m.kind) {
      EventKind.activity => c.activity,
      EventKind.sleep => c.sleep,
      EventKind.note => c.labelTertiary,
      EventKind.meal => flagged ? c.forBand(m.band!) : c.labelQuaternary,
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: [m.time, m.title, m.subtitle, ?m.delta].join(', '),
      excludeChildSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.space.s + 2),
        decoration: BoxDecoration(
          border: framed ? Border(bottom: _hair(context)) : null,
        ),
        child: Row(
          children: [
            // 44 wide, growing with large text instead of wrapping.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44),
              child: Padding(
                padding: EdgeInsets.only(right: t.space.s),
                child: Text(
                  m.time,
                  maxLines: 1,
                  softWrap: false,
                  style: t.type.footnote.copyWith(color: c.labelTertiary),
                ),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            SizedBox(width: t.space.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m.title,
                    style: t.type.subheadEmphasis.copyWith(
                      color: c.labelPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    m.subtitle,
                    style: t.type.footnote.copyWith(color: c.labelTertiary),
                  ),
                ],
              ),
            ),
            if (m.delta != null) ...[
              SizedBox(width: t.space.s),
              Text(
                m.delta!,
                style: t.type.subhead.copyWith(
                  color: flagged ? c.forBand(m.band!) : c.labelSecondary,
                  fontFeatures: t.type.footnote.fontFeatures,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Hairline row with title, subtitle and chevron, for patterns and links.
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.onTap,
    this.framed = true,
  });

  /// False inside a panel, which draws the lines between rows.
  final bool framed;

  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Pressable(
      onTap: onTap,
      semanticLabel: [title, ?subtitle].join(', '),
      excludeChildSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.space.m),
        decoration: BoxDecoration(
          border: framed ? Border(bottom: _hair(context)) : null,
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, SizedBox(width: t.space.m)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: t.type.subheadEmphasis.copyWith(
                      color: c.labelPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: t.type.footnote.copyWith(color: c.labelTertiary),
                    ),
                  ],
                ],
              ),
            ),
            SteadyIcon(
              SteadyGlyph.chevronRight,
              size: 14,
              color: c.labelQuaternary,
              strokeWidth: 1.6,
            ),
          ],
        ),
      ),
    );
  }
}

/// A short read offered in context: why it is here, its title and the one
/// line to remember. Shows a check once it has been read.
class ReadRow extends StatelessWidget {
  const ReadRow({
    super.key,
    required this.reason,
    required this.title,
    required this.body,
    this.read = false,
    this.readLabel = 'Read',
    this.onTap,
    this.framed = true,
  });

  /// False inside a panel: no hairlines above and below.
  final bool framed;

  /// Why it is shown here, e.g. "About rises after eating".
  final String reason;
  final String title;
  final String body;
  final bool read;

  /// Spoken after the title once it is read.
  final String readLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Pressable(
      onTap: onTap,
      semanticLabel: [reason, title, if (read) readLabel, body].join(', '),
      excludeChildSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.space.m),
        decoration: BoxDecoration(
          border: framed
              ? Border(top: _hair(context), bottom: _hair(context))
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: SteadyIcon(
                SteadyGlyph.learn,
                size: 18,
                color: read ? c.labelTertiary : c.tint,
                strokeWidth: 1.5,
              ),
            ),
            SizedBox(width: t.space.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reason.toUpperCase(),
                    style: t.type.caption.copyWith(
                      color: read ? c.labelTertiary : c.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: t.type.subheadEmphasis.copyWith(
                      color: c.labelPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: t.type.footnote.copyWith(
                      color: c.labelSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: t.space.s),
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: SteadyIcon(
                read ? SteadyGlyph.check : SteadyGlyph.chevronRight,
                size: read ? 16 : 14,
                color: read ? c.labelTertiary : c.labelQuaternary,
                strokeWidth: read ? 2 : 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A thin bar filled to [value] (0 to 1), e.g. how much of the Library has
/// been read. [semanticLabel] says it in words.
class ProgressLine extends StatelessWidget {
  const ProgressLine({
    super.key,
    required this.value,
    required this.semanticLabel,
    this.height = 4,
  });

  final double value;
  final String semanticLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.steady.colors;
    final v = value.clamp(0.0, 1.0);
    return Semantics(
      label: semanticLabel,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: c.fillControl),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: v,
                child: ColoredBox(color: c.tint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pattern found in the data: title and body sentence, split by
/// hairlines. With [onTap] it shows a chevron and opens more.
class PatternRow extends StatelessWidget {
  const PatternRow({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.framed = true,
  });

  /// False inside a panel, which draws the lines between rows.
  final bool framed;

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (onTap != null) {
      return LinkRow(
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        framed: framed,
      );
    }
    final t = context.steady;
    final c = t.colors;
    return MergeSemantics(
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: t.space.m),
        decoration: BoxDecoration(
          border: framed ? Border(bottom: _hair(context)) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: t.type.subheadEmphasis.copyWith(color: c.labelPrimary),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: t.type.footnote.copyWith(
                color: c.labelSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inset grouped list section (iOS settings style).
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.raised = false,
  });

  final List<Widget> children;
  final String? header;
  final String? footer;

  /// True inside a sheet, where rows sit one step lighter.
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header != null) SectionHeader(header!, inset: t.space.l),
        ClipRRect(
          borderRadius: BorderRadius.circular(t.radii.groupedList),
          child: ColoredBox(
            color: raised ? c.surfaceRaised : c.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: EdgeInsets.only(left: t.space.l),
                      child: Container(
                        height: t.radii.hairline,
                        color: c.separator,
                      ),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: EdgeInsets.fromLTRB(t.space.l, t.space.s, t.space.l, 0),
            child: Text(
              footer!,
              style: t.type.footnote.copyWith(color: c.labelTertiary),
            ),
          ),
      ],
    );
  }
}

/// A row in a [GroupedSection]: title, optional subtitle, trailing widget.
class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.selected,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final row = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: subtitle == null ? t.radii.rowHeight : 56,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: t.space.l,
          vertical: t.space.s,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: t.type.body.copyWith(color: c.labelPrimary),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: t.type.footnote.copyWith(color: c.labelTertiary),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[SizedBox(width: t.space.m), trailing!],
          ],
        ),
      ),
    );
    if (onTap == null && selected == null) {
      return MergeSemantics(child: row);
    }
    return Pressable(onTap: onTap, selected: selected, child: row);
  }
}

/// Secondary value text for a [GroupedRow] trailing slot.
class GroupedValue extends StatelessWidget {
  const GroupedValue(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return Text(
      text,
      style: t.type.body.copyWith(color: t.colors.labelTertiary),
    );
  }
}

/// Check mark for a selected [GroupedRow]; keeps its space when hidden.
class GroupedCheck extends StatelessWidget {
  const GroupedCheck({super.key, required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: visible ? 1 : 0,
    child: SteadyIcon(
      SteadyGlyph.check,
      size: 18,
      strokeWidth: 2.4,
      color: context.steady.colors.tint,
    ),
  );
}

/// Disclosure chevron for a [GroupedRow].
class GroupedChevron extends StatelessWidget {
  const GroupedChevron({super.key});

  @override
  Widget build(BuildContext context) => SteadyIcon(
    SteadyGlyph.chevronRight,
    size: 14,
    color: context.steady.colors.labelQuaternary,
  );
}

/// Borderless text input row for a [GroupedSection].
class TextFieldRow extends StatelessWidget {
  const TextFieldRow({
    super.key,
    required this.placeholder,
    required this.semanticLabel,
    this.controller,
    this.focusNode,
    this.title,
    this.unit,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.obscureText = false,
    this.autofillHints,
    this.textInputAction,
    this.minLines,
    this.maxLines = 1,
  });

  final String placeholder;
  final String semanticLabel;
  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// Optional label on the left; the field then aligns right.
  final String? title;

  /// Optional unit after the field, e.g. "g".
  final String? unit;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Hides the input (passwords). Also turns off autocorrect and
  /// suggestions so the text never reaches the keyboard's dictionary.
  final bool obscureText;

  /// e.g. `[AutofillHints.password]` so the system can fill credentials.
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;

  /// For a multi-line field, e.g. a message: [minLines] 5 and [maxLines]
  /// null grows with the text.
  final int? minLines;
  final int? maxLines;

  bool get _multiline => maxLines != 1;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final field = Semantics(
      label: semanticLabel,
      textField: true,
      child: CupertinoTextField.borderless(
        controller: controller,
        focusNode: focusNode,
        placeholder: placeholder,
        keyboardType:
            keyboardType ?? (_multiline ? TextInputType.multiline : null),
        minLines: minLines,
        maxLines: maxLines,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        obscureText: obscureText,
        autocorrect: !obscureText,
        enableSuggestions: !obscureText,
        autofillHints: autofillHints,
        textInputAction: textInputAction,
        textAlign: title == null ? TextAlign.start : TextAlign.end,
        padding: EdgeInsets.zero,
        style: t.type.body.copyWith(color: c.labelPrimary),
        placeholderStyle: t.type.body.copyWith(color: c.labelTertiary),
        cursorColor: c.tint,
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.radii.rowHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: t.space.l,
          vertical: _multiline ? t.space.m : 0,
        ),
        child: Row(
          children: [
            if (title != null) ...[
              Text(title!, style: t.type.body.copyWith(color: c.labelPrimary)),
              SizedBox(width: t.space.m),
            ],
            Expanded(child: field),
            if (unit != null) ...[
              SizedBox(width: t.space.xs),
              Text(unit!, style: t.type.body.copyWith(color: c.labelTertiary)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Row showing a data source's state, e.g. in Settings or diagnostics.
class SourceStatusRow extends StatelessWidget {
  const SourceStatusRow({super.key, required this.status, this.onTap});

  final SourceStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.steady.colors;
    final dot = switch (status.state) {
      SourceState.connected => c.live,
      SourceState.error => c.glucoseLow,
      SourceState.stale => c.glucoseHigh,
      SourceState.connecting || SourceState.needsSetup => c.labelTertiary,
    };
    return GroupedRow(
      title: status.name,
      subtitle: status.detail,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status.state == SourceState.connecting)
            const CupertinoActivityIndicator(radius: 8)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          if (onTap != null) ...[
            const SizedBox(width: 10),
            const GroupedChevron(),
          ],
        ],
      ),
    );
  }
}

/// Source and "not medical advice" footnote.
class Disclaimer extends StatelessWidget {
  const Disclaimer(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return Text(
      text,
      style: t.type.caption.copyWith(
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.4,
        color: t.colors.labelTertiary,
      ),
    );
  }
}

/// One thing the app does, for first-run screens: a thin glyph, a title
/// and a sentence.
class FeatureRow extends StatelessWidget {
  const FeatureRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.body,
  });

  final SteadyGlyph glyph;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.space.m),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 32,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SteadyIcon(glyph, size: 24, color: c.labelSecondary),
              ),
            ),
            SizedBox(width: t.space.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: t.type.headline.copyWith(color: c.labelPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    body,
                    style: t.type.subhead.copyWith(
                      color: c.labelSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
