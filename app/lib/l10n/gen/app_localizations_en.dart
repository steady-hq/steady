// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Steady';

  @override
  String get commonContinue => 'Continue';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonDone => 'Done';

  @override
  String get commonBack => 'Back';

  @override
  String get commonTryAgain => 'Try again';

  @override
  String get commonRefresh => 'Refresh';

  @override
  String get commonCopy => 'Copy';

  @override
  String get commonCopied => 'Copied';

  @override
  String get commonSettings => 'Settings';

  @override
  String get welcomeTitle => 'Steady';

  @override
  String get welcomeTagline => 'Your glucose, next to your day.';

  @override
  String get welcomeBody =>
      'See what your sensor already measures alongside meals, activity and sleep, in plain language.';

  @override
  String get welcomeStart => 'Get started';

  @override
  String get welcomeFootnote =>
      'Free and open source. No account. Your data stays on this phone.';

  @override
  String get tourTitle => 'What you will see';

  @override
  String get tourDayTitle => 'Your day at a glance';

  @override
  String get tourDayBody =>
      'The current reading and its trend, on a chart you can scroll back through every day.';

  @override
  String get tourLogTitle => 'What happened around it';

  @override
  String get tourLogBody =>
      'Log meals, activity and notes in a few taps and see them on the curve.';

  @override
  String get tourInsightsTitle => 'Patterns over weeks';

  @override
  String get tourInsightsBody =>
      'Time in range, your typical day and a report you can share as a PDF.';

  @override
  String get tourReadsTitle => 'Short reads when they fit';

  @override
  String get tourReadsBody =>
      'Plain-language notes from public health sources, offered when your day shows what they are about.';

  @override
  String get disclaimerTitle => 'Before you start';

  @override
  String get disclaimerViewerTitle => 'A viewer for your data';

  @override
  String get disclaimerBody1 =>
      'Steady shows the glucose data your sensor and apps already collect, so you can see patterns in your day.';

  @override
  String get disclaimerDeviceTitle => 'Not a medical device';

  @override
  String get disclaimerBody2 =>
      'It is not a medical device. It does not diagnose, treat or give advice on dosing or food. Keep using your sensor\'s official app for alarms, and talk with your care team about any decision.';

  @override
  String get disclaimerPrivateTitle => 'Private and independent';

  @override
  String get disclaimerBody3 =>
      'Steady is free and open source. Your data stays on this phone. Not affiliated with Abbott, Apple or Google.';

  @override
  String get disclaimerAccept => 'I understand';

  @override
  String get unitsTitle => 'Glucose units';

  @override
  String get unitsBody =>
      'Pick the units your meter and care team use. You can change this later in Settings.';

  @override
  String get unitsPickerLabel => 'Glucose units';

  @override
  String get unitsPreviewLabel => 'Example reading';

  @override
  String unitsRangePreview(String range) {
    return 'Target range $range';
  }

  @override
  String get sourceTitle => 'Connect a source';

  @override
  String get sourceBody =>
      'Choose where Steady reads glucose from. You can switch later.';

  @override
  String get sourcesScreenTitle => 'Glucose source';

  @override
  String get sourcesFooter =>
      'One source is active at a time. Switching keeps the readings you already have.';

  @override
  String get sourcesInUse => 'In use';

  @override
  String get sourcesUse => 'Use this source';

  @override
  String get sourcesDisconnect => 'Disconnect';

  @override
  String get setupDoneAction => 'Done';

  @override
  String get setupWorking => 'Working';

  @override
  String get tabHomeTitle => 'Home';

  @override
  String get tabInsightsTitle => 'Insights';

  @override
  String get libraryTitle => 'Library';

  @override
  String get libraryRead => 'Read';

  @override
  String get libraryEmpty => 'Nothing here yet';

  @override
  String get libraryEmptyBody =>
      'Short reads about glucose will be listed here.';

  @override
  String get learnLoadFailed => 'Could not load the reads';

  @override
  String get learnLoadFailedBody =>
      'Close and reopen Steady. If it keeps happening, use Send feedback in Settings.';

  @override
  String get learnEmpty => 'Not found';

  @override
  String get learnEmptyBody => 'This read is no longer here.';

  @override
  String get learnDisclaimer =>
      'General information from public health sources. Not medical advice. Talk with your care team about decisions.';

  @override
  String get snackTakeaway => 'To remember';

  @override
  String get snackBasedOn => 'Based on';

  @override
  String get snackOpenLink => 'opens in your browser';

  @override
  String get logAction => 'Log';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsGlucoseHeader => 'Glucose';

  @override
  String get settingsUnits => 'Units';

  @override
  String get settingsTargetRange => 'Target range';

  @override
  String get settingsSourceHeader => 'Source';

  @override
  String get settingsNoSource => 'No source connected';

  @override
  String get settingsChooseSource => 'Choose a source';

  @override
  String get settingsLearnHeader => 'Reads';

  @override
  String get snackAllReads => 'All reads';

  @override
  String get settingsLibraryFooter =>
      'Short reads about glucose. Steady also offers one where it fits what your day shows.';

  @override
  String get settingsOnlineReads => 'Get new reads online';

  @override
  String get settingsOnlineReadsFooter =>
      'Short reads about glucose. Steady also offers one where it fits what your day shows. Once a day it checks its website for new reads. The check sends nothing about you or your data.';

  @override
  String get settingsHelpHeader => 'Feedback and help';

  @override
  String get settingsDiagnostics => 'Diagnostics';

  @override
  String get settingsPrivacy => 'Privacy policy';

  @override
  String get settingsSupport => 'Questions and answers';

  @override
  String settingsVersion(String version) {
    return 'Version $version';
  }

  @override
  String get rangeTitle => 'Target range';

  @override
  String get rangePresetsHeader => 'Range';

  @override
  String get rangeGoalsHeader => 'Published goals';

  @override
  String get rangeLimitsHeader => 'Limits';

  @override
  String get rangeVeryHigh => 'Very high';

  @override
  String get rangeVeryLow => 'Very low';

  @override
  String get rangeLow => 'Low';

  @override
  String get rangeHigh => 'High';

  @override
  String get rangeLower => 'Lower';

  @override
  String get rangeRaise => 'Raise';

  @override
  String get rangeReset => 'Use the standard range';

  @override
  String get rangeFooter =>
      'The chart, stats, rises, insights and day score all use these limits. Agree any change with your care team.';

  @override
  String get rangeAboutLabel => 'Where these ranges come from';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSourceHeader => 'Source and sync';

  @override
  String get diagnosticsLogHeader => 'Log';

  @override
  String get diagnosticsNoLog => 'Nothing logged yet.';

  @override
  String get diagnosticsFooter =>
      'This report stays on your phone. Copy it to share it with someone helping you troubleshoot.';

  @override
  String get aboutDisclaimer =>
      'Steady is for information only. It is not a medical device, gives no alerts and no medical, dosing or food advice. Talk with your care team about decisions. Not affiliated with Abbott, Apple or Google.';

  @override
  String get logNewTitle => 'Log';

  @override
  String get logEditTitle => 'Edit';

  @override
  String get logAddAction => 'Log a meal or activity';

  @override
  String get logKindLabel => 'Entry type';

  @override
  String get logMealPlaceholder => 'What did you eat?';

  @override
  String get logMealLabel => 'What you ate';

  @override
  String get logTime => 'Time';

  @override
  String get logPickTime => 'Pick a time';

  @override
  String get logPortionHeader => 'Portion';

  @override
  String get logPortionLabel => 'Portion size';

  @override
  String get logRecentHeader => 'Recent';

  @override
  String get logActivityLabel => 'Activity';

  @override
  String get logDuration => 'Duration';

  @override
  String get logLess => 'Less';

  @override
  String get logMore => 'More';

  @override
  String get logStarted => 'Started';

  @override
  String get logNotePlaceholder =>
      'Slept badly, stressful meeting, new medication…';

  @override
  String get logNoteLabel => 'Note';

  @override
  String get logTagsHeader => 'Tags';

  @override
  String get logDelete => 'Delete entry';

  @override
  String get logDeleteConfirm => 'Delete this entry? This can\'t be undone.';

  @override
  String get logDeleteAction => 'Delete';

  @override
  String get logNotFound => 'This entry is no longer here.';
}
