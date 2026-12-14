import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../shell/page.dart';

/// Settings > Library: every read by topic, with a check on the ones that
/// have been opened and how many are left.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    return BlocBuilder<LibraryCubit, LibraryState>(
      builder: (context, state) => SteadyPage(
        title: l.libraryTitle,
        children: [
          if (!state.loaded)
            const LoadingState()
          else if (state.failed)
            EmptyState(
              key: const Key('library.failed'),
              title: l.learnLoadFailed,
              message: l.learnLoadFailedBody,
            )
          else if (state.total == 0)
            EmptyState(
              key: const Key('library.empty'),
              title: l.libraryEmpty,
              message: l.libraryEmptyBody,
            )
          else ...[
            // The bar under it says the same to a screen reader.
            ExcludeSemantics(
              child: Text(
                state.progressText,
                key: const Key('library.progress'),
                style: t.type.subhead.copyWith(color: t.colors.labelSecondary),
              ),
            ),
            SizedBox(height: t.space.s),
            ProgressLine(
              value: state.progress,
              semanticLabel: state.progressText,
            ),
            SizedBox(height: t.space.l),
            GroupedSection(
              key: const Key('library.steady'),
              header: SteadyGuide.header,
              children: [
                for (final g in state.guides)
                  Semantics(
                    label: state.isGuideRead(g) ? l.libraryRead : null,
                    child: GroupedRow(
                      key: Key('library.guide.${g.name}'),
                      title: g.title,
                      trailing: state.isGuideRead(g)
                          ? GroupedCheck(
                              key: Key('library.read.${g.readId}'),
                              visible: true,
                            )
                          : const GroupedChevron(),
                      onTap: () => context.push(switch (g) {
                        SteadyGuide.about => Routes.about,
                        SteadyGuide.methodology => Routes.methodology,
                      }),
                    ),
                  ),
              ],
            ),
            for (final section in state.sections) ...[
              SizedBox(height: t.space.l),
              GroupedSection(
                header: section.name,
                children: [
                  for (final s in section.snacks)
                    Semantics(
                      label: state.isRead(s) ? l.libraryRead : null,
                      child: GroupedRow(
                        key: Key('library.snack.${s.id}'),
                        title: s.title,
                        trailing: state.isRead(s)
                            ? GroupedCheck(
                                key: Key('library.read.${s.id}'),
                                visible: true,
                              )
                            : const GroupedChevron(),
                        onTap: () => context.push(Routes.snack(s.id)),
                      ),
                    ),
                ],
              ),
            ],
            SizedBox(height: t.space.xl),
            Disclaimer(l.learnDisclaimer),
          ],
        ],
      ),
    );
  }
}
