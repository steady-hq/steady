import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../shell/page.dart';

/// Send feedback: a message, what goes with it, a
/// look at every file, and the phone's mail app opens with it all filled
/// in. When there is no mail app, the report is shared instead and the
/// address can be copied.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _message = TextEditingController();

  /// While the message is being typed the keyboard is up: the button alone
  /// stays above it, without its caption.
  bool _typing = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SupportCubit, SupportState>(
      // A sent report starts over: the box empties with the message.
      listenWhen: (a, b) => b.message.isEmpty && a.message.isNotEmpty,
      listener: (context, state) => _message.clear(),
      builder: (context, state) {
        final cubit = context.read<SupportCubit>();
        final t = context.steady;
        Widget toggle({
          required String key,
          required String title,
          required String detail,
          required bool value,
          required ValueChanged<bool> onChanged,
        }) => GroupedRow(
          title: title,
          subtitle: detail,
          trailing: Semantics(
            label: title,
            child: CupertinoSwitch(
              key: Key(key),
              value: value,
              onChanged: onChanged,
            ),
          ),
        );
        final note = switch (state.outcome) {
          MailOutcome.sent => SupportCopy.sent,
          MailOutcome.saved => SupportCopy.saved,
          MailOutcome.opened => SupportCopy.opened,
          MailOutcome.cancelled || MailOutcome.unavailable || null => null,
        };
        return SteadyPage(
          title: SupportCopy.title,
          // Without a mail app, the one way on is the share sheet.
          bottom: state.needsShare
              ? PrimaryButton(
                  key: const Key('support.share'),
                  label: SupportCopy.share,
                  loading: state.busy,
                  onPressed: state.busy ? null : cubit.share,
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_typing) ...[
                      Text(
                        SupportCopy.sendFooter,
                        key: const Key('support.next'),
                        textAlign: TextAlign.center,
                        style: t.type.footnote.copyWith(
                          color: t.colors.labelTertiary,
                        ),
                      ),
                      SizedBox(height: t.space.s),
                    ],
                    PrimaryButton(
                      key: const Key('support.send'),
                      label: SupportCopy.send,
                      loading: state.busy,
                      onPressed: state.canSend ? cubit.send : null,
                    ),
                  ],
                ),
          children: [
            if (note != null) ...[
              GroupedSection(
                key: const Key('support.outcome'),
                children: [
                  GroupedRow(
                    title: note,
                    trailing: const GroupedCheck(visible: true),
                  ),
                ],
              ),
              SizedBox(height: t.space.xxl),
            ],
            GroupedSection(
              header: SupportCopy.messageHeader,
              footer: SupportCopy.messageFooter,
              children: [
                Focus(
                  onFocusChange: (on) => setState(() => _typing = on),
                  child: TextFieldRow(
                    key: const Key('support.message'),
                    controller: _message,
                    placeholder: SupportCopy.placeholder,
                    semanticLabel: SupportCopy.messageHeader,
                    minLines: 5,
                    maxLines: 12,
                    onChanged: cubit.setMessage,
                  ),
                ),
              ],
            ),
            SizedBox(height: t.space.xxl),
            GroupedSection(
              key: const Key('support.include'),
              header: SupportCopy.includeHeader,
              footer: SupportCopy.includeFooter,
              children: [
                toggle(
                  key: 'support.device',
                  title: SupportCopy.device,
                  detail: SupportCopy.deviceDetail,
                  value: state.choices.device,
                  onChanged: cubit.setDevice,
                ),
                toggle(
                  key: 'support.log',
                  title: SupportCopy.log,
                  detail: SupportCopy.logDetail,
                  value: state.choices.log,
                  onChanged: cubit.setLog,
                ),
                toggle(
                  key: 'support.settings',
                  title: SupportCopy.settings,
                  detail: SupportCopy.settingsDetail,
                  value: state.choices.settings,
                  onChanged: cubit.setSettings,
                ),
                GroupedRow(
                  key: const Key('support.preview'),
                  title: SupportCopy.preview,
                  trailing: const GroupedChevron(),
                  onTap: () => Navigator.of(context).push(
                    CupertinoPageRoute<void>(
                      builder: (_) => BlocProvider.value(
                        value: cubit,
                        child: const SupportPreviewScreen(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (state.needsShare) ...[
              SizedBox(height: t.space.xxl),
              const _ShareFallback(),
            ],
            if (state.error != null) ...[
              SizedBox(height: t.space.m),
              ErrorBanner(message: state.error!),
            ],
          ],
        );
      },
    );
  }
}

/// No mail app could take the email: the address to copy; the pinned
/// button shares the report.
class _ShareFallback extends StatefulWidget {
  const _ShareFallback();

  @override
  State<_ShareFallback> createState() => _ShareFallbackState();
}

class _ShareFallbackState extends State<_ShareFallback> {
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    // Bring the new section into view: it explains the changed button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    return GroupedSection(
      key: const Key('support.fallback'),
      header: SupportCopy.fallbackHeader,
      footer: SupportCopy.fallbackFooter,
      children: [
        GroupedRow(
          title: SupportCopy.address,
          trailing: PlainButton(
            key: const Key('support.copy'),
            label: _copied ? SupportCopy.copied : SupportCopy.copy,
            onPressed: () {
              unawaited(
                Clipboard.setData(
                  const ClipboardData(text: SupportCopy.address),
                ),
              );
              setState(() => _copied = true);
            },
          ),
        ),
      ],
    );
  }
}

/// Every file that goes with the email, word for word.
class SupportPreviewScreen extends StatelessWidget {
  const SupportPreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final c = t.colors;
    final mono = t.type.footnote.copyWith(
      color: c.labelSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget file(String key, String name, String text) => Column(
      key: Key(key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(t.space.l, 0, t.space.l, t.space.s),
          child: Text(
            name,
            style: t.type.footnote.copyWith(color: c.labelSecondary),
          ),
        ),
        Panel(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: t.space.m),
              child: Text(text, style: mono),
            ),
          ],
        ),
      ],
    );
    return BlocBuilder<SupportCubit, SupportState>(
      builder: (context, state) {
        final attached =
            state.choices.any &&
            state.files.any((f) => f.name != 'message.txt');
        return SteadyPage(
          title: SupportCopy.previewTitle,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.space.l),
              child: Text(
                attached
                    ? SupportCopy.previewIntro('a zip file')
                    : SupportCopy.previewEmpty,
                style: t.type.footnote.copyWith(color: c.labelTertiary),
              ),
            ),
            if (attached)
              for (final f in state.files) ...[
                SizedBox(height: t.space.xl),
                file('support.file.${f.name}', f.name, f.text),
              ]
            else ...[
              SizedBox(height: t.space.xl),
              file(
                'support.file.message',
                SupportCopy.messageHeader,
                state.message.trim().isEmpty
                    ? SupportCopy.noMessage
                    : state.message.trim(),
              ),
            ],
          ],
        );
      },
    );
  }
}
