import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' hide SourceStatus, SourceState;

import '../../l10n/gen/app_localizations.dart';

/// The one screen every source's setup renders with. It shows the current
/// [SetupStep] and answers it through the [SetupCubit].
///
/// Credentials can be sent once every field is filled. When the source
/// connects, it offers to save its readings to Apple Health.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, this.sourceId});

  /// The source being set up, for the save switch on the last step.
  final SourceId? sourceId;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _fields = <String, TextEditingController>{};

  TextEditingController _controller(SetupField f) => _fields.putIfAbsent(
    f.key,
    () =>
        TextEditingController(text: f.initialValue)
          ..addListener(() => setState(() {})),
  );

  /// Whether every field of [step] that needs an answer has one.
  bool _filled(SetupCredentials step) => step.fields.every(
    (f) =>
        f.optional ||
        (_fields[f.key]?.text ?? f.initialValue ?? '').trim().isNotEmpty,
  );

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _close(BuildContext context) {
    if (context.canPop()) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    return BlocBuilder<SetupCubit, SetupState>(
      builder: (context, state) {
        final cubit = context.read<SetupCubit>();
        final step = state.step;
        final ready = step is! SetupCredentials || _filled(step);
        final export = context.watch<GlucoseExportCubit>();
        final id = widget.sourceId;
        final body = <Widget>[
          if (step.body != null)
            Padding(
              padding: EdgeInsets.only(bottom: t.space.l),
              child: Text(
                step.body!,
                key: const Key('setup.body'),
                style: t.type.body.copyWith(color: t.colors.labelSecondary),
              ),
            ),
          if (step is SetupCredentials) ...[
            if (step.errorText != null) ErrorBanner(message: step.errorText!),
            SizedBox(height: t.space.s),
            AutofillGroup(
              child: GroupedSection(
                children: [
                  for (final f in step.fields)
                    TextFieldRow(
                      key: Key('setup.field.${f.key}'),
                      placeholder: f.label,
                      semanticLabel: f.label,
                      controller: _controller(f),
                      keyboardType: f.kind == SetupFieldKind.email
                          ? TextInputType.emailAddress
                          : null,
                      obscureText: f.kind == SetupFieldKind.password,
                      autofillHints: switch (f.kind) {
                        SetupFieldKind.email => const [AutofillHints.email],
                        SetupFieldKind.password => const [
                          AutofillHints.password,
                        ],
                        _ => null,
                      },
                      textInputAction: f == step.fields.last
                          ? TextInputAction.done
                          : TextInputAction.next,
                      onSubmitted: f == step.fields.last && !state.busy && ready
                          ? (_) => cubit.submit({
                              for (final e in _fields.entries)
                                e.key: e.value.text,
                            })
                          : null,
                    ),
                ],
              ),
            ),
            if (step.helpTitle case final help?) ...[
              SizedBox(height: t.space.xxl),
              Semantics(
                header: true,
                child: Text(
                  help,
                  style: t.type.headline.copyWith(color: t.colors.labelPrimary),
                ),
              ),
              SizedBox(height: t.space.s),
              for (final (i, line) in step.helpSteps.indexed)
                Padding(
                  padding: EdgeInsets.only(bottom: t.space.xs),
                  // The number hangs, so a wrapped step lines up under its
                  // first word.
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          '${i + 1}.',
                          style: t.type.body.copyWith(
                            color: t.colors.labelSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          line,
                          style: t.type.body.copyWith(
                            color: t.colors.labelSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
          if (step is SetupDone && id != null && export.showsFor(id))
            GroupedSection(
              key: const Key('setup.export'),
              children: [
                GroupedRow(
                  title: GlucoseExportCopy.title(export.storeName),
                  subtitle: DataSourcesCopy.saveSubtitle,
                  trailing: export.state.busy
                      ? const CupertinoActivityIndicator()
                      : Semantics(
                          label: GlucoseExportCopy.title(export.storeName),
                          child: CupertinoSwitch(
                            key: const Key('setup.export.switch'),
                            value: export.state.showsOn,
                            onChanged: export.state.loaded
                                ? export.setEnabled
                                : null,
                          ),
                        ),
                ),
              ],
            ),
          if (step is SetupSearching || state.busy)
            LoadingState(message: l.setupWorking),
        ];
        final String? actionLabel = switch (step) {
          SetupInfo(:final actionLabel) => actionLabel,
          SetupPermission(:final actionLabel) => actionLabel,
          SetupCredentials(:final actionLabel) => actionLabel,
          SetupScanSensor(:final actionLabel) => actionLabel,
          SetupSearching() => null,
          SetupDone() => l.setupDoneAction,
          SetupFailed(:final canRetry) => canRetry ? l.commonTryAgain : null,
        };
        return ColoredBox(
          color: t.colors.background,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GlowBackdrop(
                  color: t.colors.glucoseInRange,
                  neutral: true,
                ),
              ),
              Positioned.fill(
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: t.space.l),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 44,
                          // The title centered on the screen, whether or
                          // not Cancel is there.
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 72,
                                ),
                                child: Text(
                                  state.sourceName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.type.headline.copyWith(
                                    color: t.colors.labelPrimary,
                                  ),
                                ),
                              ),
                              if (step is! SetupDone)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: PlainButton(
                                    key: const Key('setup.cancel'),
                                    label: l.commonCancel,
                                    onPressed: () => _close(context),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: EdgeInsets.only(top: t.space.xxl),
                            children: [
                              if (step is SetupDone ||
                                  (step is SetupInfo && step.isWarning))
                                Padding(
                                  padding: EdgeInsets.only(bottom: t.space.m),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: SteadyIcon(
                                      step is SetupDone
                                          ? SteadyGlyph.check
                                          : SteadyGlyph.warning,
                                      size: 32,
                                      color: step is SetupDone
                                          ? t.colors.live
                                          : t.colors.glucoseHigh,
                                    ),
                                  ),
                                ),
                              Semantics(
                                header: true,
                                child: Text(
                                  step.title,
                                  key: const Key('setup.title'),
                                  style: t.type.title1.copyWith(
                                    color: t.colors.labelPrimary,
                                  ),
                                ),
                              ),
                              SizedBox(height: t.space.l),
                              ...body,
                            ],
                          ),
                        ),
                        if (actionLabel != null)
                          Padding(
                            padding: EdgeInsets.only(bottom: t.space.l),
                            child: PrimaryButton(
                              key: const Key('setup.action'),
                              label: actionLabel,
                              loading: state.busy,
                              onPressed: state.busy || !ready
                                  ? null
                                  : step is SetupDone
                                  ? () => _close(context)
                                  : () => cubit.submit({
                                      for (final e in _fields.entries)
                                        e.key: e.value.text,
                                    }),
                            ),
                          ),
                      ],
                    ),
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
