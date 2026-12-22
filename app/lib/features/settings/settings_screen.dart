import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart' show GlucoseUnit;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' hide GlucoseUnit;
import 'package:steady_ui/steady_ui.dart' as ui show SourceStatus;

import '../../app/dependencies.dart';
import '../../app/links.dart';
import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../shell/page.dart';
import '../sources/source_status_ui.dart';
import '../sources/rows.dart';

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
                  mergeSemantics: false,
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
                      Flexible(child: GroupedValue(settings.rangeText)),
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
            const _GlucoseSourceSection(),
            const _FromHealthSection(),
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
                          Flexible(child: GroupedValue(library.progressText)),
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

/// Glucose source: where glucose comes from and how it is, and whether
/// the primary's readings are saved to Apple Health (only while a primary
/// is on). The footer says where readings are kept, or where to allow
/// saving when Apple Health refuses it.
class _GlucoseSourceSection extends StatelessWidget {
  const _GlucoseSourceSection();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context).healthStoreName;
    final sources = context.watch<SourcesCubit>().state;
    final arrivals = context.watch<HealthArrivalsCubit>().state;
    final newest = context.watch<NewestReadingCubit>().state;
    final export = context.watch<GlucoseExportCubit>();
    final line = glucoseLine(
      sources: sources,
      arrivals: arrivals,
      now: newest.now,
      newestPrimary: newest.primary,
      store: store,
    );
    final primary = sources.primaryRow;
    // Saving follows the primary while it brings readings: not while it
    // is off or signed out.
    final showsSave =
        primary != null &&
        sources.primaryOn &&
        !isSignedOut(primary) &&
        export.showsFor(primary.id);
    return GroupedSection(
      key: const Key('settings.data'),
      header: DataSourcesCopy.glucoseHeader,
      footer: glucoseFooter(
        store: store,
        showsSave: showsSave,
        save: export.state,
        saveProblem: export.hasProblem,
      ),
      children: [
        SourceStatusRow(
          key: const Key('settings.source'),
          status: ui.SourceStatus(
            name: DataSourcesCopy.glucose,
            state: uiSourceState(line.state),
            detail: line.subtitle,
          ),
          onTap: () => context.push(Routes.sources),
        ),
        if (showsSave)
          GroupedRow(
            key: const Key('settings.export.row'),
            title: GlucoseExportCopy.title(export.storeName),
            trailing: export.state.busy
                ? const CupertinoActivityIndicator()
                : Semantics(
                    label: GlucoseExportCopy.title(export.storeName),
                    child: CupertinoSwitch(
                      key: const Key('settings.export'),
                      value: export.state.showsOn,
                      onChanged: export.state.loaded ? export.setEnabled : null,
                    ),
                  ),
          ),
      ],
    );
  }
}

/// From Apple Health: what has arrived of each kind Steady reads, values
/// only, and "Choose in Apple Health", which asks the first time and
/// opens the system settings after that. Hidden where the phone has no
/// health store.
class _FromHealthSection extends StatelessWidget {
  const _FromHealthSection();

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final store = AppScope.of(context).healthStoreName;
    if (store == null) return const SizedBox.shrink();
    final arrivals = context.watch<HealthArrivalsCubit>().state;
    final now = context.watch<NewestReadingCubit>().state.now;
    final choice = context.watch<HealthChoiceCubit>();
    final rows = healthRows(
      arrivals,
      now: now,
      formats: Formats(use24h: MediaQuery.alwaysUse24HourFormatOf(context)),
    );
    return Padding(
      padding: EdgeInsets.only(top: t.space.xxl),
      child: GroupedSection(
        key: const Key('settings.health'),
        header: DataSourcesCopy.fromHeader(store),
        footer: DataSourcesCopy.healthFooter(
          store,
          anyMissing: arrivals.loaded && arrivals.anyMissing,
        ),
        children: [
          for (final r in rows)
            ValueRow(
              key: Key('settings.health.${r.key}'),
              title: r.title,
              value: r.value,
            ),
          ActionRow(
            key: const Key('settings.health.choose'),
            label: DataSourcesCopy.choose(store),
            busy: choice.state.busy,
            onTap: choice.choose,
          ),
        ],
      ),
    );
  }
}

/// The live reading on the Lock Screen and in the Dynamic Island, where
/// the phone has it; nothing elsewhere.
class _LiveActivitySection extends StatefulWidget {
  const _LiveActivitySection();

  @override
  State<_LiveActivitySection> createState() => _LiveActivitySectionState();
}

class _LiveActivitySectionState extends State<_LiveActivitySection> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the notification prompt or the system settings: the
    // system may allow the view now, or no longer.
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(context.read<LiveActivityCubit>().recheck()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final copy = defaultTargetPlatform == TargetPlatform.android
        ? LiveActivityCopy.android
        : LiveActivityCopy.ios;
    return BlocBuilder<LiveActivityCubit, LiveActivityView>(
      builder: (context, view) {
        if (!view.available) return const SizedBox.shrink();
        final cubit = context.read<LiveActivityCubit>();
        return Padding(
          padding: EdgeInsets.only(top: t.space.xxl),
          child: GroupedSection(
            header: copy.header,
            footer: copy.footer,
            children: [
              GroupedRow(
                title: LiveActivityCopy.title,
                subtitle: view.subtitle(copy),
                trailing: Semantics(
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
    final rating = AppScope.of(context).rating;
    return BlocProvider(
      create: (_) => RatingStatusCubit(rating)..load(),
      child: BlocBuilder<RatingStatusCubit, RatingStatus?>(
        builder: (context, status) => GroupedSection(
          footer: RatingCopy.testFooter,
          children: [
            GroupedRow(
              key: const Key('settings.ratingStatus'),
              title: RatingCopy.statusRow,
              trailing: GroupedValue(
                status == null ? '' : RatingCopy.status(status.standing),
              ),
            ),
            GroupedRow(
              key: const Key('settings.ratingLast'),
              title: RatingCopy.lastMomentRow,
              subtitle: switch (status?.last) {
                null => 'None yet',
                final m => RatingCopy.moment(m),
              },
            ),
            GroupedRow(
              title: RatingCopy.forceRow,
              trailing: Semantics(
                child: CupertinoSwitch(
                  key: const Key('settings.ratingForce'),
                  value: status?.standing.forced ?? false,
                  onChanged: status == null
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
