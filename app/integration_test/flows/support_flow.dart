import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:steady_core/steady_core.dart';
import 'package:steady_features/steady_features.dart';

import 'e2e_dependencies.dart';
import 'flow_helpers.dart';

/// Settings > Send feedback: write a message, add the diagnostics log,
/// read every file before it goes, and the mail sheet opens addressed to
/// support with the zip attached. Then again on a phone without Mail: the
/// report is shared instead and the address can be copied.
///
/// Shared by `test/e2e/` and `integration_test/`.
Future<void> sendFeedbackAndReportIssue(WidgetTester tester) async {
  final mailer = RecordingMailer();
  final deps = e2eDependencies(
    settings: const AppSettings(
      activeSource: SourceId.demo,
      disclaimerAccepted: true,
      onboardingComplete: true,
    ),
    mailer: mailer,
  );
  deps.log.add('sync', 'failed for someone@example.com at 142 mg/dL');
  await startApp(tester, deps);
  await tapKey(tester, 'tab.settings');
  await reveal(tester, find.byKey(const Key('settings.contact')));
  await tapKey(tester, 'settings.contact');
  expect(find.text('Send feedback'), findsWidgets);
  expect(find.text('Continue in Mail'), findsOneWidget);

  // Nothing to send without a message.
  await tapKey(tester, 'support.send');
  expect(mailer.composed, isEmpty);

  await tester.enterText(
    find.descendant(
      of: find.byKey(const Key('support.message')),
      matching: find.byType(EditableText),
    ),
    'The week view is lovely.',
  );
  await tester.pumpAndSettle();

  // App and phone by default; the log only once switched on.
  await tapKey(tester, 'support.preview');
  expect(find.byKey(const Key('support.file.app.txt')), findsOneWidget);
  expect(find.byKey(const Key('support.file.log.txt')), findsNothing);
  await tapKey(tester, 'page.back');
  await tapKey(tester, 'support.log');
  await tapKey(tester, 'support.preview');
  final log = find.byKey(const Key('support.file.log.txt'));
  await reveal(tester, log);
  expect(
    find.descendant(of: log, matching: find.textContaining('[email]')),
    findsOneWidget,
  );
  expect(find.textContaining('someone@example.com'), findsNothing);
  await tapKey(tester, 'page.back');

  await tapKey(tester, 'support.send');
  final email = mailer.composed.single;
  expect(email.to, supportAddress);
  expect(email.subject, startsWith('Steady support, '));
  expect(email.body, startsWith('The week view is lovely.'));
  final zip = ZipDecoder().decodeBytes(email.attachment!);
  final names = zip.files.map((f) => f.name).toSet();
  expect(names, {
    'steady-report/message.txt',
    'steady-report/app.txt',
    'steady-report/log.txt',
  });
  final logText = utf8.decode(
    zip.files.firstWhere((f) => f.name.endsWith('log.txt')).content
        as List<int>,
  );
  expect(logText, isNot(contains('142')));
  await reveal(tester, find.byKey(const Key('support.outcome')));
  expect(find.byKey(const Key('support.outcome')), findsOneWidget);
  // Sent: the box is empty again, so the same report is not sent twice.
  await tapKey(tester, 'support.send');
  expect(mailer.composed, hasLength(1));
  await tapKey(tester, 'page.back');

  // No mail account: share the report, copy the address.
  mailer.outcome = MailOutcome.unavailable;
  await tapKey(tester, 'settings.contact');
  await tester.enterText(
    find.descendant(
      of: find.byKey(const Key('support.message')),
      matching: find.byType(EditableText),
    ),
    'Sync stopped after the update.',
  );
  await tester.pumpAndSettle();
  await tapKey(tester, 'support.send');
  await reveal(tester, find.byKey(const Key('support.fallback')));
  expect(find.byKey(const Key('support.fallback')), findsOneWidget);
  expect(find.byKey(const Key('support.send')), findsNothing);
  await tapKey(tester, 'support.share');
  expect(mailer.shared.single.subject, startsWith('Steady support, '));
  await tapKey(tester, 'support.copy');
  expect(find.text('Copied'), findsOneWidget);
  await endApp(tester);
}
