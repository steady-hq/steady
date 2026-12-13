import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart'
    show SharedPerson, SourceAccount, SourceId, SourceState;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' hide SourceState;

import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../shell/page.dart';
import 'rows.dart';

/// The glucose source page: the primary with its "Use" switch, account
/// and status; the other sources to switch to; Apple Health, which fills
/// gaps next to it; and Sign Out. With no primary it offers the sources
/// to connect. Apple Health is not in the list: it is connected on its
/// own, from Settings ("Choose in Apple Health") or onboarding.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});

  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  @override
  void initState() {
    super.initState();
    // Someone may have started or stopped sharing since sign-in.
    final cubit = context.read<SourcesCubit>();
    final primary = cubit.state.primary;
    if (primary != null) unawaited(cubit.refreshPeople(primary));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    final cubit = context.read<SourcesCubit>();
    final state = context.watch<SourcesCubit>().state;
    final newest = context.watch<NewestReadingCubit>().state;
    final primary = state.primaryRow;
    final health = state.secondaryRow;
    // Sample data last: it is for trying the app.
    final others =
        [
          for (final r in state.rows)
            if (r.id != state.secondary && r.id != primary?.id) r,
        ]..sort(
          (a, b) =>
              (a.id == SourceId.demo ? 1 : 0) - (b.id == SourceId.demo ? 1 : 0),
        );

    void open(SourceRowState row) {
      if (row.state == SourceState.connected ||
          row.state == SourceState.stale) {
        cubit.activate(row.id);
      } else {
        context.push(Routes.sourceSetup(row.id.value));
      }
    }

    Widget sourceRow(SourceRowState row, {required String title}) => GroupedRow(
      key: Key('source.${row.id.value}'),
      title: title,
      subtitle: row.description,
      trailing: const GroupedChevron(),
      onTap: () => open(row),
    );

    final gap = SizedBox(height: t.space.xxl);
    return SteadyPage(
      title: l.sourcesScreenTitle,
      children: [
        if (primary != null) ...[
          _PrimaryGroup(row: primary, on: state.primaryOn, newest: newest),
          if (primary.account case final account?
              when account.canChoosePerson) ...[
            gap,
            _PeopleGroup(row: primary, account: account),
          ],
          if (others.isNotEmpty) ...[
            gap,
            GroupedSection(
              key: const Key('sources.others'),
              header: DataSourcesCopy.otherSources,
              footer: DataSourcesCopy.oneAtATime,
              children: [for (final r in others) sourceRow(r, title: r.name)],
            ),
          ],
        ] else
          GroupedSection(
            key: const Key('sources.connect'),
            footer: DataSourcesCopy.oneAtATime,
            children: [
              for (final r in others)
                sourceRow(r, title: DataSourcesCopy.connect(r.name)),
            ],
          ),
        if (health != null) ...[
          gap,
          GroupedSection(
            key: const Key('sources.health'),
            footer: primary == null && health.state != SourceState.needsSetup
                ? DataSourcesCopy.healthOnlyFooter(health.name)
                : DataSourcesCopy.fillsGapsFooter(health.name),
            children: [
              ValueRow(
                title: health.name,
                value: health.state == SourceState.needsSetup
                    ? DataSourcesCopy.notConnected
                    : DataSourcesCopy.fillsGaps,
              ),
            ],
          ),
        ],
        if (primary != null && primary.needsLogin) ...[
          gap,
          GroupedSection(
            children: [
              ActionRow(
                key: const Key('sources.signout'),
                label: DataSourcesCopy.signOut(primary.name),
                destructive: true,
                onTap: () => _confirmSignOut(context, primary),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _confirmSignOut(BuildContext context, SourceRowState row) async {
    final l = AppLocalizations.of(context);
    final cubit = context.read<SourcesCubit>();
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (popup) => CupertinoActionSheet(
        message: Text(DataSourcesCopy.signOutMessage(row.name)),
        actions: [
          CupertinoActionSheetAction(
            key: const Key('sources.signout.confirm'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(popup).pop(true),
            child: const Text(DataSourcesCopy.signOutAction),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          key: const Key('sources.signout.cancel'),
          onPressed: () => Navigator.of(popup).pop(false),
          child: Text(l.commonCancel),
        ),
      ),
    );
    if (ok ?? false) await cubit.disconnect(row.id);
  }
}

/// The source in use: "Use LibreLinkUp", the account it reads with and
/// whose glucose that is, and how it is. Signed out, a row to sign in
/// again.
class _PrimaryGroup extends StatelessWidget {
  const _PrimaryGroup({
    required this.row,
    required this.on,
    required this.newest,
  });

  final SourceRowState row;
  final bool on;
  final NewestReading newest;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SourcesCubit>();
    final account = row.account;
    final detail = primaryDetail(
      row: row,
      on: on,
      now: newest.now,
      newest: newest.primary,
    );
    final use = DataSourcesCopy.use(row.name);
    return GroupedSection(
      key: const Key('sources.primary'),
      footer: DataSourcesCopy.useFooter(
        signsIn: row.needsLogin && !isSignedOut(row),
      ),
      children: [
        GroupedRow(
          title: use,
          trailing: Semantics(
            label: use,
            child: CupertinoSwitch(
              key: const Key('sources.use'),
              value: on,
              onChanged: cubit.setPrimaryOn,
            ),
          ),
        ),
        if (account != null && account.email.isNotEmpty)
          ValueRow(
            key: const Key('sources.account'),
            title: DataSourcesCopy.account,
            value: account.email,
          ),
        if (account != null &&
            account.sharedBy.isNotEmpty &&
            !account.canChoosePerson)
          ValueRow(
            key: const Key('sources.sharedBy'),
            title: DataSourcesCopy.sharedBy,
            value: account.sharedBy,
          ),
        ValueRow(
          key: const Key('sources.status'),
          title: DataSourcesCopy.status,
          value:
              on &&
                  newest.primary != null &&
                  !isSignedOut(row) &&
                  (detail.state == SourceState.connected ||
                      detail.state == SourceState.stale)
              ? DataSourcesCopy.updated(detail.subtitle)
              : detail.subtitle,
        ),
        if (on && isSignedOut(row))
          GroupedRow(
            key: const Key('sources.signin'),
            title: DataSourcesCopy.signInAgainRow,
            trailing: const GroupedChevron(),
            onTap: () => context.push(Routes.sourceSetup(row.id.value)),
          ),
      ],
    );
  }
}

/// Whose glucose to show, for an account that follows several people
/// (LibreLinkUp): each person with a check on the one shown. Picking
/// someone else asks first, since their readings replace the ones there.
class _PeopleGroup extends StatelessWidget {
  const _PeopleGroup({required this.row, required this.account});

  final SourceRowState row;
  final SourceAccount account;

  @override
  Widget build(BuildContext context) => GroupedSection(
    key: const Key('sources.people'),
    header: DataSourcesCopy.sharedBy,
    footer: DataSourcesCopy.peopleFooter(account.people.length),
    children: [
      for (final p in account.people)
        GroupedRow(
          key: Key('sources.person.${p.id}'),
          title: DataSourcesCopy.person(p.name),
          selected: p.id == account.personId,
          trailing: GroupedCheck(visible: p.id == account.personId),
          onTap: p.id == account.personId ? null : () => _confirm(context, p),
        ),
    ],
  );

  Future<void> _confirm(BuildContext context, SharedPerson to) async {
    final l = AppLocalizations.of(context);
    final cubit = context.read<SourcesCubit>();
    final export = context.read<GlucoseExportCubit>();
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (popup) => CupertinoActionSheet(
        message: Text(
          DataSourcesCopy.choosePersonMessage(
            source: row.name,
            from: account.sharedBy,
            to: to.name,
            savingTo: export.state.enabled ? export.storeName : null,
          ),
        ),
        actions: [
          CupertinoActionSheetAction(
            key: const Key('sources.person.confirm'),
            onPressed: () => Navigator.of(popup).pop(true),
            child: Text(DataSourcesCopy.choosePersonAction(to.name)),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          key: const Key('sources.person.cancel'),
          onPressed: () => Navigator.of(popup).pop(false),
          child: Text(l.commonCancel),
        ),
      ),
    );
    if (ok ?? false) await cubit.choosePerson(row.id, to.id);
  }
}
