import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get appName;

  /// No description provided for @commonContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get commonContinue;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get commonDone;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @commonTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commonTryAgain;

  /// No description provided for @commonRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get commonRefresh;

  /// No description provided for @commonCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get commonCopy;

  /// No description provided for @commonCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get commonCopied;

  /// No description provided for @commonSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get commonSettings;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Steady'**
  String get welcomeTitle;

  /// No description provided for @welcomeTagline.
  ///
  /// In en, this message translates to:
  /// **'Your glucose, next to your day.'**
  String get welcomeTagline;

  /// No description provided for @welcomeBody.
  ///
  /// In en, this message translates to:
  /// **'See what your sensor already measures alongside meals, activity and sleep, in plain language.'**
  String get welcomeBody;

  /// No description provided for @welcomeStart.
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get welcomeStart;

  /// No description provided for @welcomeFootnote.
  ///
  /// In en, this message translates to:
  /// **'Free and open source. No account. Your data stays on this phone.'**
  String get welcomeFootnote;

  /// No description provided for @tourTitle.
  ///
  /// In en, this message translates to:
  /// **'What you will see'**
  String get tourTitle;

  /// No description provided for @tourDayTitle.
  ///
  /// In en, this message translates to:
  /// **'Your day at a glance'**
  String get tourDayTitle;

  /// No description provided for @tourDayBody.
  ///
  /// In en, this message translates to:
  /// **'The current reading and its trend, on a chart you can scroll back through every day.'**
  String get tourDayBody;

  /// No description provided for @tourLogTitle.
  ///
  /// In en, this message translates to:
  /// **'What happened around it'**
  String get tourLogTitle;

  /// No description provided for @tourLogBody.
  ///
  /// In en, this message translates to:
  /// **'Log meals, activity and notes in a few taps and see them on the curve.'**
  String get tourLogBody;

  /// No description provided for @tourInsightsTitle.
  ///
  /// In en, this message translates to:
  /// **'Patterns over weeks'**
  String get tourInsightsTitle;

  /// No description provided for @tourInsightsBody.
  ///
  /// In en, this message translates to:
  /// **'Time in range, your typical day and a report you can share as a PDF.'**
  String get tourInsightsBody;

  /// No description provided for @tourReadsTitle.
  ///
  /// In en, this message translates to:
  /// **'Short reads when they fit'**
  String get tourReadsTitle;

  /// No description provided for @tourReadsBody.
  ///
  /// In en, this message translates to:
  /// **'Plain-language notes from public health sources, offered when your day shows what they are about.'**
  String get tourReadsBody;

  /// No description provided for @disclaimerTitle.
  ///
  /// In en, this message translates to:
  /// **'Before you start'**
  String get disclaimerTitle;

  /// No description provided for @disclaimerViewerTitle.
  ///
  /// In en, this message translates to:
  /// **'A viewer for your data'**
  String get disclaimerViewerTitle;

  /// No description provided for @disclaimerBody1.
  ///
  /// In en, this message translates to:
  /// **'Steady shows the glucose data your sensor and apps already collect, so you can see patterns in your day.'**
  String get disclaimerBody1;

  /// No description provided for @disclaimerDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'Not a medical device'**
  String get disclaimerDeviceTitle;

  /// No description provided for @disclaimerBody2.
  ///
  /// In en, this message translates to:
  /// **'It is not a medical device. It does not diagnose, treat or give advice on dosing or food. Keep using your sensor\'s official app for alarms, and talk with your care team about any decision.'**
  String get disclaimerBody2;

  /// No description provided for @disclaimerPrivateTitle.
  ///
  /// In en, this message translates to:
  /// **'Private and independent'**
  String get disclaimerPrivateTitle;

  /// No description provided for @disclaimerBody3.
  ///
  /// In en, this message translates to:
  /// **'Steady is free and open source. Your data stays on this phone. Not affiliated with Abbott, Apple or Google.'**
  String get disclaimerBody3;

  /// No description provided for @disclaimerAccept.
  ///
  /// In en, this message translates to:
  /// **'I understand'**
  String get disclaimerAccept;

  /// No description provided for @unitsTitle.
  ///
  /// In en, this message translates to:
  /// **'Glucose units'**
  String get unitsTitle;

  /// No description provided for @unitsBody.
  ///
  /// In en, this message translates to:
  /// **'Pick the units your meter and care team use. You can change this later in Settings.'**
  String get unitsBody;

  /// No description provided for @unitsPickerLabel.
  ///
  /// In en, this message translates to:
  /// **'Glucose units'**
  String get unitsPickerLabel;

  /// No description provided for @unitsPreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'Example reading'**
  String get unitsPreviewLabel;

  /// No description provided for @unitsRangePreview.
  ///
  /// In en, this message translates to:
  /// **'Target range {range}'**
  String unitsRangePreview(String range);

  /// No description provided for @sourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect a source'**
  String get sourceTitle;

  /// No description provided for @sourceBody.
  ///
  /// In en, this message translates to:
  /// **'Choose where Steady reads glucose from. You can switch later.'**
  String get sourceBody;

  /// No description provided for @sourcesScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Glucose source'**
  String get sourcesScreenTitle;

  /// No description provided for @sourcesFooter.
  ///
  /// In en, this message translates to:
  /// **'One source is active at a time. Switching keeps the readings you already have.'**
  String get sourcesFooter;

  /// No description provided for @sourcesInUse.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get sourcesInUse;

  /// No description provided for @sourcesUse.
  ///
  /// In en, this message translates to:
  /// **'Use this source'**
  String get sourcesUse;

  /// No description provided for @sourcesDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get sourcesDisconnect;

  /// No description provided for @setupDoneAction.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get setupDoneAction;

  /// No description provided for @setupWorking.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get setupWorking;

  /// No description provided for @tabHomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHomeTitle;

  /// No description provided for @tabInsightsTitle.
  ///
  /// In en, this message translates to:
  /// **'Insights'**
  String get tabInsightsTitle;

  /// No description provided for @libraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// No description provided for @libraryRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get libraryRead;

  /// No description provided for @libraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get libraryEmpty;

  /// No description provided for @libraryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Short reads about glucose will be listed here.'**
  String get libraryEmptyBody;

  /// No description provided for @learnLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the reads'**
  String get learnLoadFailed;

  /// No description provided for @learnLoadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Close and reopen Steady. If it keeps happening, use Send feedback in Settings.'**
  String get learnLoadFailedBody;

  /// No description provided for @learnEmpty.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get learnEmpty;

  /// No description provided for @learnEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'This read is no longer here.'**
  String get learnEmptyBody;

  /// No description provided for @learnDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'General information from public health sources. Not medical advice. Talk with your care team about decisions.'**
  String get learnDisclaimer;

  /// No description provided for @snackTakeaway.
  ///
  /// In en, this message translates to:
  /// **'To remember'**
  String get snackTakeaway;

  /// No description provided for @snackBasedOn.
  ///
  /// In en, this message translates to:
  /// **'Based on'**
  String get snackBasedOn;

  /// No description provided for @snackOpenLink.
  ///
  /// In en, this message translates to:
  /// **'opens in your browser'**
  String get snackOpenLink;

  /// No description provided for @logAction.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get logAction;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsGlucoseHeader.
  ///
  /// In en, this message translates to:
  /// **'Glucose'**
  String get settingsGlucoseHeader;

  /// No description provided for @settingsUnits.
  ///
  /// In en, this message translates to:
  /// **'Units'**
  String get settingsUnits;

  /// No description provided for @settingsTargetRange.
  ///
  /// In en, this message translates to:
  /// **'Target range'**
  String get settingsTargetRange;

  /// No description provided for @settingsSourceHeader.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get settingsSourceHeader;

  /// No description provided for @settingsNoSource.
  ///
  /// In en, this message translates to:
  /// **'No source connected'**
  String get settingsNoSource;

  /// No description provided for @settingsChooseSource.
  ///
  /// In en, this message translates to:
  /// **'Choose a source'**
  String get settingsChooseSource;

  /// No description provided for @settingsLearnHeader.
  ///
  /// In en, this message translates to:
  /// **'Reads'**
  String get settingsLearnHeader;

  /// No description provided for @snackAllReads.
  ///
  /// In en, this message translates to:
  /// **'All reads'**
  String get snackAllReads;

  /// No description provided for @settingsLibraryFooter.
  ///
  /// In en, this message translates to:
  /// **'Short reads about glucose. Steady also offers one where it fits what your day shows.'**
  String get settingsLibraryFooter;

  /// No description provided for @settingsOnlineReads.
  ///
  /// In en, this message translates to:
  /// **'Get new reads online'**
  String get settingsOnlineReads;

  /// No description provided for @settingsOnlineReadsFooter.
  ///
  /// In en, this message translates to:
  /// **'Short reads about glucose. Steady also offers one where it fits what your day shows. Once a day it checks its website for new reads. The check sends nothing about you or your data.'**
  String get settingsOnlineReadsFooter;

  /// No description provided for @settingsHelpHeader.
  ///
  /// In en, this message translates to:
  /// **'Feedback and help'**
  String get settingsHelpHeader;

  /// No description provided for @settingsDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get settingsDiagnostics;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get settingsPrivacy;

  /// No description provided for @settingsSupport.
  ///
  /// In en, this message translates to:
  /// **'Questions and answers'**
  String get settingsSupport;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsVersion(String version);

  /// No description provided for @rangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Target range'**
  String get rangeTitle;

  /// No description provided for @rangePresetsHeader.
  ///
  /// In en, this message translates to:
  /// **'Range'**
  String get rangePresetsHeader;

  /// No description provided for @rangeGoalsHeader.
  ///
  /// In en, this message translates to:
  /// **'Published goals'**
  String get rangeGoalsHeader;

  /// No description provided for @rangeLimitsHeader.
  ///
  /// In en, this message translates to:
  /// **'Limits'**
  String get rangeLimitsHeader;

  /// No description provided for @rangeVeryHigh.
  ///
  /// In en, this message translates to:
  /// **'Very high'**
  String get rangeVeryHigh;

  /// No description provided for @rangeVeryLow.
  ///
  /// In en, this message translates to:
  /// **'Very low'**
  String get rangeVeryLow;

  /// No description provided for @rangeLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get rangeLow;

  /// No description provided for @rangeHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get rangeHigh;

  /// No description provided for @rangeLower.
  ///
  /// In en, this message translates to:
  /// **'Lower'**
  String get rangeLower;

  /// No description provided for @rangeRaise.
  ///
  /// In en, this message translates to:
  /// **'Raise'**
  String get rangeRaise;

  /// No description provided for @rangeReset.
  ///
  /// In en, this message translates to:
  /// **'Use the standard range'**
  String get rangeReset;

  /// No description provided for @rangeFooter.
  ///
  /// In en, this message translates to:
  /// **'The chart, stats, rises, insights and day score all use these limits. Agree any change with your care team.'**
  String get rangeFooter;

  /// No description provided for @rangeAboutLabel.
  ///
  /// In en, this message translates to:
  /// **'Where these ranges come from'**
  String get rangeAboutLabel;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsSourceHeader.
  ///
  /// In en, this message translates to:
  /// **'Source and sync'**
  String get diagnosticsSourceHeader;

  /// No description provided for @diagnosticsLogHeader.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get diagnosticsLogHeader;

  /// No description provided for @diagnosticsNoLog.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged yet.'**
  String get diagnosticsNoLog;

  /// No description provided for @diagnosticsFooter.
  ///
  /// In en, this message translates to:
  /// **'This report stays on your phone. Copy it to share it with someone helping you troubleshoot.'**
  String get diagnosticsFooter;

  /// No description provided for @aboutDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Steady is for information only. It is not a medical device, gives no alerts and no medical, dosing or food advice. Talk with your care team about decisions. Not affiliated with Abbott, Apple or Google.'**
  String get aboutDisclaimer;

  /// No description provided for @logNewTitle.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get logNewTitle;

  /// No description provided for @logEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get logEditTitle;

  /// No description provided for @logAddAction.
  ///
  /// In en, this message translates to:
  /// **'Log a meal or activity'**
  String get logAddAction;

  /// No description provided for @logKindLabel.
  ///
  /// In en, this message translates to:
  /// **'Entry type'**
  String get logKindLabel;

  /// No description provided for @logMealPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'What did you eat?'**
  String get logMealPlaceholder;

  /// No description provided for @logMealLabel.
  ///
  /// In en, this message translates to:
  /// **'What you ate'**
  String get logMealLabel;

  /// No description provided for @logTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get logTime;

  /// No description provided for @logPickTime.
  ///
  /// In en, this message translates to:
  /// **'Pick a time'**
  String get logPickTime;

  /// No description provided for @logPortionHeader.
  ///
  /// In en, this message translates to:
  /// **'Portion'**
  String get logPortionHeader;

  /// No description provided for @logPortionLabel.
  ///
  /// In en, this message translates to:
  /// **'Portion size'**
  String get logPortionLabel;

  /// No description provided for @logRecentHeader.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get logRecentHeader;

  /// No description provided for @logActivityLabel.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get logActivityLabel;

  /// No description provided for @logDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get logDuration;

  /// No description provided for @logLess.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get logLess;

  /// No description provided for @logMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get logMore;

  /// No description provided for @logStarted.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get logStarted;

  /// No description provided for @logNotePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Slept badly, stressful meeting, new medication…'**
  String get logNotePlaceholder;

  /// No description provided for @logNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get logNoteLabel;

  /// No description provided for @logTagsHeader.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get logTagsHeader;

  /// No description provided for @logDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete entry'**
  String get logDelete;

  /// No description provided for @logDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this entry? This can\'t be undone.'**
  String get logDeleteConfirm;

  /// No description provided for @logDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get logDeleteAction;

  /// No description provided for @logNotFound.
  ///
  /// In en, this message translates to:
  /// **'This entry is no longer here.'**
  String get logNotFound;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
