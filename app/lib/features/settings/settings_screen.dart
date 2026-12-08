import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart' show GlucoseUnit;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' hide GlucoseUnit;

import '../../app/dependencies.dart';
import '../../app/links.dart';
import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../shell/page.dart';
import '../sources/source_status_ui.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    final version = AppScope.of(context).version;
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, settings) {
        final cubit = context.read<SettingsCubit>();
        return SteadyPage(
          title: l.settingsTitle,
          children: [
            GroupedSection(
              header: l.settingsGlucoseHeader,
              children: [
                GroupedRow(
                  title: l.settingsUnits,
                  trailing: SizedBox(
                    width: 180,
                    child: SegmentedPicker<GlucoseUnit>(
                      key: const Key('settings.units'),
                      semanticLabel: l.settingsUnits,
                      options: [
                        for (final u in GlucoseUnit.values)
                          SegmentOption(u, ShellCopy.unitName(u)),
                      ],
                      selected: settings.unit,
                      onChanged: cubit.setUnit,
                    ),
                  ),
                ),
                GroupedRow(
                  key: const Key('settings.range'),
                  title: l.settingsTargetRange,
                  subtitle: RangeCopy.name(settings.settings.rangePreset),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GroupedValue(settings.rangeText),
                      const SizedBox(width: 8),
                      const GroupedChevron(),
                    ],
                  ),
                  onTap: () => context.push(Routes.targetRange),
                ),
              ],
            ),
            const _LiveActivitySection(),
            SizedBox(height: t.space.xxl),
            const _DataSourcesSection(),
            SizedBox(height: t.space.xxl),
            const _ReportNameSection(),
            SizedBox(height: t.space.xxl),
            GroupedSection(
              header: l.settingsLearnHeader,
              footer: settings.settings.onlineReads
                  ? l.settingsOnlineReadsFooter
                  : l.settingsLibraryFooter,
              children: [
                BlocBuilder<LibraryCubit, LibraryState>(
                  builder: (context, library) => GroupedRow(
                    key: const Key('settings.library'),
                    title: l.libraryTitle,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (library.loaded &&
                            !library.failed &&
                            library.total > 0)
                          GroupedValue(library.progressText),
                        const SizedBox(width: 8),
                        const GroupedChevron(),
                      ],
                    ),
                    onTap: () => context.push(Routes.library),
                  ),
                ),
                GroupedRow(
                  title: l.settingsOnlineReads,
                  trailing: Semantics(
                    label: l.settingsOnlineReads,
                    child: CupertinoSwitch(
                      key: const Key('settings.onlineReads'),
                      value: settings.settings.onlineReads,
                      onChanged: settings.loaded ? cubit.setOnlineReads : null,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: t.space.xxl),
            GroupedSection(
              header: l.settingsHelpHeader,
              footer: l.settingsVersion(version),
              children: [
                GroupedRow(
                  key: const Key('settings.contact'),
                  title: SupportCopy.row,
                  trailing: const GroupedChevron(),
                  onTap: () => context.push(Routes.support),
                ),
                // The App Store review page; Steady is in no other store
                // yet.
                if (defaultTargetPlatform == TargetPlatform.iOS)
                  GroupedRow(
                    key: const Key('settings.rate'),
                    title: RatingCopy.rateRow,
                    trailing: const GroupedChevron(),
                    onTap: AppScope.of(context).reviewAsker.openReviewPage,
                  ),
                GroupedRow(
                  key: const Key('settings.support'),
                  title: l.settingsSupport,
                  trailing: const GroupedChevron(),
                  onTap: () =>
                      AppScope.of(context)
                          .openPage(context, SteadyLinks.support),
                ),
                GroupedRow(
                  key: const Key('settings.privacy'),
                  title: l.settingsPrivacy,
                  trailing: const GroupedChevron(),
                  onTap: () =>
                      AppScope.of(context)
                          .openPage(context, SteadyLinks.privacy),
                ),
                GroupedRow(
                  key: const Key('settings.opensource'),
                  title: OpenSourceCopy.settingsRow,
                  trailing: const GroupedChevron(),
                  onTap: () => context.push(Routes.openSource),
                ),
              ],
            ),
            if (AppScope.of(context).flags.editable) ...[
              SizedBox(height: t.space.xxl),
              GroupedSection(
                header: FeatureFlagsCopy.settingsHeader,
                footer: FeatureFlagsCopy.settingsFooter,
                children: [
                  GroupedRow(
                    key: const Key('settings.diagnostics'),
                    title: l.settingsDiagnostics,
                    trailing: const GroupedChevron(),
                    onTap: () => context.push(Routes.diagnostics),
                  ),
                  GroupedRow(
                    key: const Key('settings.flags'),
                    title: FeatureFlagsCopy.title,
                    trailing: const GroupedChevron(),
                    onTap: () => context.push(Routes.featureFlags),
                  ),
                ],
              ),
              SizedBox(height: t.space.xxl),
              const _RatingTestSection(),
            ],
          ],
        );
      },
    );
  }
}

/// Data sources: where glucose comes from, whether it is saved to Apple
/// Health or Health Connect, and whether steps, workouts and sleep are
/// read from there, each with its state, plus the way to the system page
/// where health access is changed. The health rows are left out where the
/// phone has no health store, and the save row while glucose comes from
/// the health store itself.
class _DataSourcesSection extends StatelessWidget {
  const _DataSourcesSection();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final accessUrl = AppScope.of(context).healthAccessUrl;
    final workouts = context.watch<WorkoutImportCubit>();
    final sleep = context.watch<SleepImportCubit>();
    final steps = context.watch<StepsImportCubit>();
    final export = context.watch<GlucoseExportCubit>();
    final imports = <ImportSwitchCubit>[steps, workouts, sleep];
    final store = [
      ...imports,
      export,
    ].where((c) => c.state.available).map((c) => c.storeName).firstOrNull;
    return BlocBuilder<SourcesCubit, SourcesState>(
      builder: (context, sources) {
        final row = sources.activeRow;
        final canSave = export.showsFor(sources.active);
        // A problem with one switch is said under the section; otherwise
        // what the section is about, and what saving does while it is on.
        final problem = [
          if (canSave) export,
          ...imports,
        ].where((c) => c.state.available && c.hasProblem).firstOrNull;
        final footer =
            problem?.state.footer ??
            (canSave && export.state.enabled
                ? export.state.footer
                : store == null
                ? null
                : DataSourcesCopy.footer(store, canSave: canSave));
        return GroupedSection(
          key: const Key('settings.data'),
          header: DataSourcesCopy.header,
          footer: footer,
          children: [
            if (row != null)
              // Each row names the kind of data, with where it comes from
              // under it.
              SourceStatusRow(
                key: const Key('settings.source'),
                status: () {
                  final s = uiSourceStatus(row);
                  return SourceStatus(
                    name: DataSourcesCopy.glucose,
                    state: s.state,
                    detail: '${s.name} · ${s.detail}',
                  );
                }(),
                onTap: () => context.push(Routes.sources),
              )
            else
              GroupedRow(
                key: const Key('settings.source'),
                title: l.settingsChooseSource,
                subtitle: l.settingsNoSource,
                trailing: const GroupedChevron(),
                onTap: () => context.push(Routes.sources),
              ),
            if (canSave)
              _ImportRow(
                key: const Key('settings.export.row'),
                switchKey: const Key('settings.export'),
                title: GlucoseExportCopy.title(export.storeName),
                subtitle: GlucoseExportCopy.subtitle(row?.name ?? ''),
                view: export.state,
                onChanged: export.setEnabled,
              ),
            if (steps.state.available)
              _ImportRow(
                key: const Key('settings.steps.row'),
                switchKey: const Key('settings.steps'),
                title: StepsImportCopy.title,
                subtitle: steps.storeName,
                view: steps.state,
                onChanged: steps.setEnabled,
              ),
            if (workouts.state.available)
              _ImportRow(
                key: const Key('settings.workouts.row'),
                switchKey: const Key('settings.workouts'),
                title: WorkoutImportCopy.title,
                subtitle: workouts.storeName,
                view: workouts.state,
                onChanged: workouts.setEnabled,
              ),
            if (sleep.state.available)
              _ImportRow(
                key: const Key('settings.sleep.row'),
                switchKey: const Key('settings.sleep'),
                title: SleepImportCopy.title,
                subtitle: sleep.storeName,
                view: sleep.state,
                onChanged: sleep.setEnabled,
              ),
            if (store != null && accessUrl != null)
              GroupedRow(
                key: const Key('settings.health_access'),
                title: DataSourcesCopy.manageAccess(store),
                subtitle: DataSourcesCopy.manageAccessDetail,
                trailing: const GroupedChevron(),
                onTap: () => AppScope.of(context).openUrl(accessUrl),
              ),
          ],
        );
      },
    );
  }
}

/// The live reading on the Lock Screen and in the Dynamic Island, where
/// the phone has it; nothing elsewhere.
class _LiveActivitySection extends StatelessWidget {
  const _LiveActivitySection();

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return BlocBuilder<LiveActivityCubit, LiveActivityView>(
      builder: (context, view) {
        if (!view.available) return const SizedBox.shrink();
        final cubit = context.read<LiveActivityCubit>();
        return Padding(
          padding: EdgeInsets.only(top: t.space.xxl),
          child: GroupedSection(
            header: LiveActivityCopy.header,
            footer: LiveActivityCopy.footer,
            children: [
              GroupedRow(
                title: LiveActivityCopy.title,
                subtitle: view.subtitle,
                trailing: Semantics(
                  label: LiveActivityCopy.title,
                  child: CupertinoSwitch(
                    key: const Key('settings.liveActivity'),
                    value: view.enabled,
                    onChanged: view.loaded ? cubit.setEnabled : null,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One switch: what it reads or saves, and from or to where.
class _ImportRow extends StatelessWidget {
  const _ImportRow({
    super.key,
    required this.switchKey,
    required this.title,
    required this.subtitle,
    required this.view,
    required this.onChanged,
  });

  final Key switchKey;
  final String title;
  final String subtitle;
  final WorkoutImportView view;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GroupedRow(
      title: title,
      subtitle: subtitle,
      trailing: view.busy
          ? const CupertinoActivityIndicator()
          : Semantics(
              label: title,
              child: CupertinoSwitch(
                key: switchKey,
                value: view.enabled,
                onChanged: view.loaded ? onChanged : null,
              ),
            ),
    );
  }
}

/// The name printed at the top of shared reports. Saved when editing
/// ends, not on every key, so the rest of the app is not refreshed while
/// typing.
class _ReportNameSection extends StatefulWidget {
  const _ReportNameSection();

  @override
  State<_ReportNameSection> createState() => _ReportNameSectionState();
}

class _ReportNameSectionState extends State<_ReportNameSection> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  late final SettingsCubit _cubit = context.read<SettingsCubit>();
  bool _filled = false;

  @override
  void initState() {
    super.initState();
    _cubit;
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  void _save() => _cubit.setReportName(_name.text);

  @override
  void dispose() {
    if (_focus.hasFocus) _save();
    _focus.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state;
    if (settings.loaded && !_filled) {
      _filled = true;
      _name.text = settings.settings.reportName;
    }
    return GroupedSection(
      key: const Key('settings.reports'),
      header: Templates.reportsHeader,
      footer: Templates.reportNameNote,
      children: [
        TextFieldRow(
          key: const Key('settings.reportName'),
          title: Templates.reportNameSetting,
          controller: _name,
          focusNode: _focus,
          placeholder: Templates.reportNameHint,
          semanticLabel: Templates.reportNameSetting,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
        ),
      ],
    );
  }
}

/// Test builds: how close this phone is to a rating ask, and a switch to
/// count as a regular so the two moments can be tried at once.
class _RatingTestSection extends StatelessWidget {
  const _RatingTestSection();

  @override
  Widget build(BuildContext context) {
    final moments = AppScope.of(context).rating.moments;
    return BlocProvider(
      create: (_) => RatingStatusCubit(moments)..load(),
      child: BlocBuilder<RatingStatusCubit, RatingStanding?>(
        builder: (context, standing) => GroupedSection(
          footer: RatingCopy.testFooter,
          children: [
            GroupedRow(
              key: const Key('settings.ratingStatus'),
              title: RatingCopy.statusRow,
              trailing: GroupedValue(
                standing == null ? '' : RatingCopy.status(standing),
              ),
            ),
            GroupedRow(
              title: RatingCopy.forceRow,
              trailing: Semantics(
                label: RatingCopy.forceRow,
                child: CupertinoSwitch(
                  key: const Key('settings.ratingForce'),
                  value: standing?.forced ?? false,
                  onChanged: standing == null
                      ? null
                      : context.read<RatingStatusCubit>().setForced,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
