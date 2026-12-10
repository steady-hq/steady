import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:steady_ui/steady_ui.dart';

/// A row with a title and a value: the title at its own width, the value
/// right-aligned in what is left; from 1.3x text the value moves under
/// the title, as iOS does at large sizes, so neither breaks mid-word.
class ValueRow extends StatelessWidget {
  const ValueRow({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
  });

  final String title;
  final String value;

  /// A line under the title, e.g. "Older from Apple Health".
  final String? subtitle;

  /// Text scale from which the value goes under the title.
  static const stackAtTextScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final stacked =
        MediaQuery.textScalerOf(context).scale(10) / 10 >= stackAtTextScale;
    if (stacked) {
      return GroupedRow(
        title: title,
        subtitle: [?subtitle, if (value.isNotEmpty) value].join('\n'),
      );
    }
    final c = t.colors;
    return MergeSemantics(
      child: ConstrainedBox(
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
              SizedBox(width: t.space.m),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: t.type.body.copyWith(color: c.labelTertiary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that is one action: its label in tint, left-aligned like the
/// other rows, no chevron ("Choose in Apple Health"); [destructive] for a
/// centered red label ("Sign Out of LibreLinkUp").
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.label,
    required this.onTap,
    this.busy = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool busy;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final text = Text(
      label,
      textAlign: destructive ? TextAlign.center : TextAlign.start,
      style: t.type.body.copyWith(
        color: destructive
            ? c.glucoseLow
            : onTap == null || busy
            ? c.labelTertiary
            : c.tint,
      ),
    );
    return Pressable(
      semanticLabel: label,
      excludeChildSemantics: true,
      onTap: busy ? null : onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: t.radii.rowHeight),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: t.space.l,
            vertical: t.space.s,
          ),
          child: Row(
            children: [
              Expanded(child: destructive ? Center(child: text) : text),
              if (busy) ...[
                SizedBox(width: t.space.m),
                const CupertinoActivityIndicator(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
