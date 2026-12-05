import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

/// Opens the share sheet for [options] (the first is the default) and
/// returns the period picked, or null on Cancel.
Future<ShareOption?> showShareSheet(
  BuildContext context, {
  required List<ShareOption> options,
  required String reportName,
}) => showCupertinoModalPopup<ShareOption>(
  context: context,
  builder: (_) => ShareSheet(options: options, reportName: reportName),
);

/// Picks the period of the report before it is made: the last 14 days by
/// default, or what Insights shows now. Shows the name the report will
/// carry, which is set in Settings.
class ShareSheet extends StatefulWidget {
  const ShareSheet({
    super.key,
    required this.options,
    required this.reportName,
  });

  final List<ShareOption> options;
  final String reportName;

  @override
  State<ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<ShareSheet> {
  late ShareOption _chosen = widget.options.first;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final name = widget.reportName.trim();
    return Container(
      key: const Key('share.sheet'),
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(t.radii.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        t.space.screen,
        t.space.s - 2,
        t.space.screen,
        0,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              SizedBox(
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        Templates.reportLink,
                        style: t.type.headline.copyWith(color: c.labelPrimary),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PlainButton(
                        key: const Key('share.cancel'),
                        label: Templates.shareCancel,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: t.space.m),
              MergeSemantics(
                child: Column(
                  key: const Key('share.summary'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _chosen.title.toUpperCase(),
                      style: t.type.caption.copyWith(color: c.labelTertiary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _chosen.dates,
                      style: t.type.title2.copyWith(color: c.labelPrimary),
                    ),
                    SizedBox(height: t.space.xs + 2),
                    Text(
                      Templates.shareContents,
                      style: t.type.footnote.copyWith(color: c.labelTertiary),
                    ),
                  ],
                ),
              ),
              SizedBox(height: t.space.xl),
              GroupedSection(
                header: Templates.sharePeriod,
                raised: true,
                children: [
                  for (final o in widget.options)
                    GroupedRow(
                      key: Key('share.option.${o.id}'),
                      title: o.title,
                      subtitle: o.note,
                      selected: o == _chosen,
                      trailing: GroupedCheck(visible: o == _chosen),
                      onTap: () => setState(() => _chosen = o),
                    ),
                ],
              ),
              SizedBox(height: t.space.l),
              GroupedSection(
                footer: Templates.shareNameNote,
                raised: true,
                children: [
                  GroupedRow(
                    key: const Key('share.name'),
                    title: Templates.shareName,
                    trailing: GroupedValue(
                      name.isEmpty ? Templates.shareNameNone : name,
                    ),
                  ),
                ],
              ),
              SizedBox(height: t.space.xl),
              PrimaryButton(
                key: const Key('share.confirm'),
                label: Templates.sharePdf,
                onPressed: () => Navigator.of(context).pop(_chosen),
              ),
              SizedBox(height: t.space.l),
            ],
          ),
        ),
      ),
    );
  }
}
