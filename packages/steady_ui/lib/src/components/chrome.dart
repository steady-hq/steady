import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tokens/typography.dart';
import 'controls.dart';
import 'icons.dart';
import 'pressable.dart';

class SteadyTabItem {
  const SteadyTabItem({required this.label, required this.glyph, this.id});

  final String label;
  final SteadyGlyph glyph;

  /// Names the tab's button for tests: its key is `tab.<id>`.
  final String? id;

  /// The tabs: Home, Insights, Settings.
  static const standard = [
    SteadyTabItem(id: 'home', label: 'Home', glyph: SteadyGlyph.today),
    SteadyTabItem(
      id: 'insights',
      label: 'Insights',
      glyph: SteadyGlyph.insights,
    ),
    SteadyTabItem(
      id: 'settings',
      label: 'Settings',
      glyph: SteadyGlyph.settings,
    ),
  ];
}

/// Bottom tab bar with blur. Height includes the bottom safe area.
class SteadyTabBar extends StatelessWidget {
  const SteadyTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<SteadyTabItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: EdgeInsets.only(top: 6, bottom: bottom > 0 ? bottom : 8),
          decoration: BoxDecoration(
            color: c.tabBar,
            border: Border(
              top: BorderSide(color: c.separator, width: t.radii.hairline),
            ),
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Pressable(
                    key: items[i].id == null
                        ? null
                        : ValueKey('tab.${items[i].id}'),
                    onTap: () => onTap(i),
                    selected: i == index,
                    semanticLabel: items[i].label,
                    excludeChildSemantics: true,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SteadyIcon(
                          items[i].glyph,
                          color: i == index ? c.tint : c.labelTertiary,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          items[i].label,
                          maxLines: 1,
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.2),
                          style: t.type.tabLabel.copyWith(
                            color: i == index ? c.tint : c.labelTertiary,
                          ),
                        ),
                      ],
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

/// Large title row with trailing actions (e.g. the + log button).
class NavHeader extends StatelessWidget {
  const NavHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.quiet = false,
    this.semanticTitle,
    this.leading,
  });

  final String title;
  final List<Widget> actions;

  /// Sits on the title's first line, before it: the back button of a
  /// pushed page. Its round fill lines up with the content's left edge.
  final Widget? leading;

  /// True where the content under it is the headline (the Home reading):
  /// the title is a small caption line instead of a large title.
  final bool quiet;

  /// What a screen reader says for the title, when it differs.
  final String? semanticTitle;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    // A large title grows with the text size only so far, as on iOS.
    final scaler = quiet
        ? MediaQuery.textScalerOf(context)
        : MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: SteadyType.largeTitleMaxScale);
    final titleText = Semantics(
      container: true,
      header: true,
      label: semanticTitle,
      excludeSemantics: semanticTitle != null,
      child: quiet
          ? Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.type.caption.copyWith(color: t.colors.labelTertiary),
            )
          : Text(
              title,
              textScaler: scaler,
              style: t.type.largeTitle.copyWith(color: t.colors.labelPrimary),
            ),
    );
    final lead = leading;
    if (lead == null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(child: titleText),
            ...actions,
          ],
        ),
      );
    }
    // The leading control is centred on the title's first line, however
    // large the text is, and a title that wraps wraps beside it.
    final style = quiet ? t.type.caption : t.type.largeTitle;
    final fontSize = style.fontSize ?? 17;
    final line = scaler.scale(fontSize) * (style.height ?? 1.2);
    final row = math.max(44.0, line);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          height: row,
          // A 44pt target around a 34pt fill: shift by the 5pt inset so
          // the fill's edge meets the content's left edge.
          child: Transform.translate(
            offset: const Offset(-5, 0),
            child: Center(child: lead),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: (row - line) / 2),
            child: titleText,
          ),
        ),
        ...actions.map(
          (a) => SizedBox(
            height: row,
            child: Center(child: a),
          ),
        ),
      ],
    );
  }
}

/// Date header with previous / next day buttons. A null callback disables.
class DayPager extends StatelessWidget {
  const DayPager({
    super.key,
    required this.dateLine,
    required this.dayName,
    required this.onPrevious,
    required this.onNext,
    this.previousLabel = 'Previous day',
    this.nextLabel = 'Next day',
    this.compact = false,
  });

  /// A smaller title, for a pager under a page's own large title.
  final bool compact;

  /// e.g. "29 November".
  final String dateLine;

  /// e.g. "Saturday" or "Today".
  final String dayName;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String previousLabel;
  final String nextLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateLine.toUpperCase(),
                  style: t.type.caption.copyWith(color: c.labelTertiary),
                ),
                const SizedBox(height: 2),
                Text(
                  dayName,
                  style: (compact ? t.type.title2 : t.type.largeTitle).copyWith(
                    color: c.labelPrimary,
                    fontWeight: compact ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        SteadyIconButton(
          glyph: SteadyGlyph.chevronLeft,
          semanticLabel: previousLabel,
          onPressed: onPrevious,
          size: 18,
          strokeWidth: 2,
        ),
        SteadyIconButton(
          glyph: SteadyGlyph.chevronRight,
          semanticLabel: nextLabel,
          onPressed: onNext,
          size: 18,
          strokeWidth: 2,
        ),
      ],
    );
  }
}

/// Content of a modal sheet: grabber, Cancel / title / Save, then [child].
/// Present it with the platform's sheet route; this widget only draws.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required this.title,
    required this.onCancel,
    required this.onSave,
    required this.child,
    this.cancelLabel = 'Cancel',
    this.saveLabel = 'Save',
  });

  final String title;
  final VoidCallback onCancel;

  /// Null disables Save.
  final VoidCallback? onSave;
  final Widget child;
  final String cancelLabel;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(t.radii.sheet),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: t.space.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: t.space.s - 2),
          Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: c.labelQuaternary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          SizedBox(height: t.space.xs),
          // The bar's words grow only so far, so Cancel, the title and
          // Save never run into each other.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: SteadyType.controlMaxScale,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Semantics(
                    container: true,
                    header: true,
                    child: Text(
                      title,
                      style: t.type.headline.copyWith(color: c.labelPrimary),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: PlainButton(label: cancelLabel, onPressed: onCancel),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: PlainButton(
                      label: saveLabel,
                      onPressed: onSave,
                      emphasized: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: t.space.m),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Progress dots for a multi-step flow; the current dot is wider.
class StepDots extends StatelessWidget {
  const StepDots({super.key, required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    return Semantics(
      label: 'Step ${index + 1} of $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            AnimatedContainer(
              duration: t.motion.standard,
              width: i == index ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i <= index ? c.labelPrimary : c.labelQuaternary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
