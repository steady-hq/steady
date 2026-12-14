import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../shell/page.dart';

/// Test builds only: a switch for every feature flag. Switches are saved
/// on the phone and take effect at the next launch; the footer says so
/// once something changed.
class FeatureFlagsScreen extends StatelessWidget {
  const FeatureFlagsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FeatureFlagsCubit, FeatureFlagsView>(
      builder: (context, view) {
        final cubit = context.read<FeatureFlagsCubit>();
        return SteadyPage(
          title: FeatureFlagsCopy.title,
          actions: [
            PlainButton(
              key: const Key('flags.reset'),
              label: FeatureFlagsCopy.reset,
              onPressed: view.anyOverridden ? cubit.reset : null,
            ),
          ],
          children: [
            if (view.loaded)
              GroupedSection(
                footer: view.changedSinceLaunch
                    ? FeatureFlagsCopy.reopen
                    : FeatureFlagsCopy.footer,
                children: [
                  for (final row in view.rows)
                    GroupedRow(
                      key: Key('flags.row.${row.flag.key}'),
                      title: row.flag.title,
                      subtitle: row.subtitle,
                      trailing: Semantics(
                        child: CupertinoSwitch(
                          key: Key('flags.${row.flag.key}'),
                          value: row.on,
                          onChanged: row.builtIn
                              ? (on) => cubit.set(row.flag, on)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
