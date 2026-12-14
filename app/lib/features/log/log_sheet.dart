import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart' show ActivityKind;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../l10n/gen/app_localizations.dart';

/// The quick-add and edit sheet for a meal, activity or note. It renders
/// [LogEditorCubit]'s state and closes itself once the entry is saved or
/// deleted.
class LogSheet extends StatefulWidget {
  const LogSheet({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  State<LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<LogSheet> {
  final _title = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _sync(context.read<LogEditorCubit>().state);
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Keeps the text fields in step when the Cubit changes the text, e.g. a
  /// recent meal or a note tag.
  void _sync(LogEditorState s) {
    if (_title.text != s.title) _title.text = s.title;
    if (_note.text != s.note) _note.text = s.note;
  }

  void _close() {
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cubit = context.read<LogEditorCubit>();
    return BlocConsumer<LogEditorCubit, LogEditorState>(
      listener: (context, s) {
        _sync(s);
        if (s.status == LogEditorStatus.saved ||
            s.status == LogEditorStatus.deleted) {
          _close();
        }
      },
      builder: (context, s) => SheetScaffold(
        title: s.isNew ? l.logNewTitle : l.logEditTitle,
        cancelLabel: l.commonCancel,
        onCancel: _close,
        onSave: s.canSave ? cubit.save : null,
        child: switch (s.status) {
          LogEditorStatus.loading => const LoadingState(),
          LogEditorStatus.notFound => EmptyState(
            title: l.logNotFound,
            message: '',
          ),
          _ => _form(context, s, cubit, l),
        },
      ),
    );
  }

  Widget _form(
    BuildContext context,
    LogEditorState s,
    LogEditorCubit cubit,
    AppLocalizations l,
  ) {
    final t = context.steady;
    final gap = SizedBox(height: t.space.xl);
    return ListView(
      controller: widget.scrollController,
      padding: EdgeInsets.only(bottom: t.space.xxxl),
      children: [
        SegmentedPicker<LogKind>(
          key: const Key('log.kind'),
          options: [
            for (final k in LogKind.values) SegmentOption(k, LogCopy.kind(k)),
          ],
          selected: s.kind,
          onChanged: s.isNew ? cubit.setKind : null,
          semanticLabel: l.logKindLabel,
        ),
        gap,
        ...switch (s.kind) {
          LogKind.meal => _meal(context, s, cubit, l),
          LogKind.activity => _activity(context, s, cubit, l),
          LogKind.note => _noteFields(context, s, cubit, l),
        },
        if (!s.isNew) ...[gap, _DeleteRow(onConfirmed: cubit.delete)],
      ],
    );
  }

  Widget _timeRow(BuildContext context, String title, LogEditorState s) =>
      GroupedRow(
        title: title,
        mergeSemantics: false,
        trailing: TimeValueChip(
          key: const Key('log.time'),
          label: s.timeLabel,
          semanticLabel: '$title, ${s.timeLabel}',
          onTap: () => _pickTime(context, s),
        ),
      );

  List<Widget> _meal(
    BuildContext context,
    LogEditorState s,
    LogEditorCubit cubit,
    AppLocalizations l,
  ) {
    final t = context.steady;
    return [
      GroupedSection(
        raised: true,
        children: [
          TextFieldRow(
            key: const Key('log.title'),
            controller: _title,
            placeholder: l.logMealPlaceholder,
            semanticLabel: l.logMealLabel,
            onChanged: cubit.setTitle,
          ),
          _timeRow(context, l.logTime, s),
        ],
      ),
      SizedBox(height: t.space.xl),
      SectionHeader(l.logPortionHeader, inset: t.space.l),
      SegmentedPicker<Portion>(
        key: const Key('log.portion'),
        options: [
          for (final p in Portion.values) SegmentOption(p, LogCopy.portion(p)),
        ],
        selected: s.portion,
        onChanged: cubit.setPortion,
        semanticLabel: l.logPortionLabel,
      ),
      if (s.recent.isNotEmpty) ...[
        SizedBox(height: t.space.xl),
        GroupedSection(
          header: l.logRecentHeader,
          raised: true,
          children: [
            for (final (i, r) in s.recent.indexed)
              GroupedRow(
                key: Key('log.recent.$i'),
                title: r.title,
                subtitle: r.subtitle,
                onTap: () => cubit.pickRecent(r),
              ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _activity(
    BuildContext context,
    LogEditorState s,
    LogEditorCubit cubit,
    AppLocalizations l,
  ) {
    final t = context.steady;
    final choices = [
      ...LogCopy.activityChoices,
      if (!LogCopy.activityChoices.contains(s.activity)) s.activity,
    ];
    return [
      GroupedSection(
        raised: true,
        children: [
          for (final ActivityKind k in choices)
            GroupedRow(
              key: Key('log.activity.${k.name}'),
              title: LogCopy.activity(k),
              selected: k == s.activity,
              trailing: GroupedCheck(visible: k == s.activity),
              onTap: () => cubit.setActivity(k),
            ),
        ],
      ),
      SizedBox(height: t.space.xl),
      GroupedSection(
        raised: true,
        children: [
          GroupedRow(
            title: l.logDuration,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: GroupedValue(LogCopy.minutes(s.minutes))),
                SizedBox(width: t.space.m),
                StepperControl(
                  key: const Key('log.duration'),
                  onDecrement: s.minutes > LogEditorCubit.minuteStep
                      ? cubit.lessMinutes
                      : null,
                  onIncrement: s.minutes < LogEditorCubit.maxMinutes
                      ? cubit.moreMinutes
                      : null,
                  decrementLabel: l.logLess,
                  incrementLabel: l.logMore,
                ),
              ],
            ),
          ),
          _timeRow(context, l.logStarted, s),
        ],
      ),
    ];
  }

  List<Widget> _noteFields(
    BuildContext context,
    LogEditorState s,
    LogEditorCubit cubit,
    AppLocalizations l,
  ) {
    final t = context.steady;
    final c = t.colors;
    return [
      GroupedSection(
        raised: true,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: t.space.l,
              vertical: t.space.m,
            ),
            child: Semantics(
              label: l.logNoteLabel,
              textField: true,
              child: CupertinoTextField.borderless(
                key: const Key('log.note'),
                controller: _note,
                placeholder: l.logNotePlaceholder,
                onChanged: cubit.setNote,
                minLines: 4,
                maxLines: 8,
                padding: EdgeInsets.zero,
                style: t.type.body.copyWith(color: c.labelPrimary),
                placeholderStyle: t.type.body.copyWith(color: c.labelTertiary),
                cursorColor: c.tint,
              ),
            ),
          ),
          _timeRow(context, l.logTime, s),
        ],
      ),
      SizedBox(height: t.space.xl),
      SectionHeader(l.logTagsHeader, inset: t.space.l),
      Wrap(
        spacing: t.space.s,
        runSpacing: t.space.s,
        children: [
          for (final tag in LogCopy.noteTags)
            ChipTag(
              key: Key('log.tag.$tag'),
              label: tag,
              selected: s.hasTag(tag),
              onTap: () => cubit.toggleTag(tag),
            ),
        ],
      ),
    ];
  }

  Future<void> _pickTime(BuildContext context, LogEditorState s) async {
    final cubit = context.read<LogEditorCubit>();
    final l = AppLocalizations.of(context);
    final latest = s.latest!;
    final earliest = s.earliest!;
    var initial = s.time?.toLocal() ?? latest;
    if (initial.isAfter(latest)) initial = latest;
    if (initial.isBefore(earliest)) initial = earliest;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (popup) {
        final t = popup.steady;
        return Container(
          height: 300,
          color: t.colors.surfaceRaised,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: t.space.s),
                    child: PlainButton(
                      key: const Key('log.time.done'),
                      label: l.commonDone,
                      emphasized: true,
                      onPressed: () => Navigator.of(popup).pop(),
                    ),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    label: l.logPickTime,
                    child: CupertinoDatePicker(
                      key: const Key('log.time.picker'),
                      initialDateTime: initial,
                      minimumDate: earliest,
                      maximumDate: latest,
                      use24hFormat: true,
                      onDateTimeChanged: cubit.setTime,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Delete entry", with a confirmation sheet.
class _DeleteRow extends StatelessWidget {
  const _DeleteRow({required this.onConfirmed});

  final Future<void> Function() onConfirmed;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    return GroupedSection(
      raised: true,
      children: [
        Pressable(
          key: const Key('log.delete'),
          semanticLabel: l.logDelete,
          excludeChildSemantics: true,
          onTap: () => _confirm(context),
          child: SizedBox(
            height: t.radii.rowHeight,
            child: Center(
              child: Text(
                l.logDelete,
                style: t.type.body.copyWith(color: t.colors.glucoseLow),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirm(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (popup) => CupertinoActionSheet(
        message: Text(l.logDeleteConfirm),
        actions: [
          CupertinoActionSheetAction(
            key: const Key('log.delete.confirm'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(popup).pop(true),
            child: Text(l.logDeleteAction),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(popup).pop(false),
          child: Text(l.commonCancel),
        ),
      ),
    );
    if (ok ?? false) await onConfirmed();
  }
}
