import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../l10n/gen/app_localizations.dart';
import '../shell/page.dart';

/// Source status, sync cursor, reading counts and the local log (never a
/// reading's value),
/// with a Copy action for sharing when troubleshooting.
class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    return BlocBuilder<DiagnosticsCubit, DiagnosticsState>(
      builder: (context, state) {
        final cubit = context.read<DiagnosticsCubit>();
        final mono = t.type.footnote.copyWith(
          color: t.colors.labelSecondary,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
        Widget lines(String key, List<String> items, String empty) => Padding(
          key: Key(key),
          padding: EdgeInsets.symmetric(horizontal: t.space.l),
          child: Text(items.isEmpty ? empty : items.join('\n'), style: mono),
        );
        return SteadyPage(
          title: l.diagnosticsTitle,
          actions: [
            PlainButton(
              key: const Key('diagnostics.refresh'),
              label: l.commonRefresh,
              onPressed: cubit.refresh,
            ),
            PlainButton(
              key: const Key('diagnostics.copy'),
              label: l.commonCopy,
              emphasized: true,
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: state.report)),
            ),
          ],
          children: state.loading
              ? [const LoadingState()]
              : [
                  GroupedSection(
                    header: l.diagnosticsSourceHeader,
                    footer: l.diagnosticsFooter,
                    children: [
                      for (final f in state.source)
                        GroupedRow(
                          title: f.label,
                          trailing: GroupedValue(f.value),
                        ),
                    ],
                  ),
                  SizedBox(height: t.space.xxl),
                  SectionHeader(l.diagnosticsLogHeader, inset: t.space.l),
                  lines(
                    'diagnostics.log',
                    state.log.take(100).toList(),
                    l.diagnosticsNoLog,
                  ),
                ],
        );
      },
    );
  }
}
