/// Every route path in the app. Feature screens navigate with these.
abstract final class Routes {
  static const welcome = '/welcome';
  static String welcomeSetup(String sourceId) => '/welcome/setup/$sourceId';

  static const today = '/today';
  static const insights = '/insights';
  static String snack(String id) => '/read/$id';

  /// The quick-add sheet; [kind] preselects meal, activity or note.
  static const logNew = '/log/new';
  static String logNewOf(String kind) => '/log/new?kind=$kind';

  /// A new entry that starts at [time] instead of now.
  static String logNewAt(DateTime? time) => time == null
      ? logNew
      : '/log/new?at=${time.toUtc().millisecondsSinceEpoch}';
  static String logEntry(String id) => '/log/entry/$id';

  static const settings = '/settings';
  static const targetRange = '/settings/range';
  static const rangeAbout = '/settings/range/about';
  static const sources = '/settings/sources';
  static String sourceSetup(String sourceId) =>
      '/settings/sources/setup/$sourceId';

  /// Test builds only.
  static const diagnostics = '/settings/diagnostics';

  /// Contact support: a message and chosen files, by email.
  static const support = '/settings/support';

  /// Test builds only.
  static const featureFlags = '/settings/flags';
  static const library = '/settings/library';
  static const about = '/settings/library/about';
  static const methodology = '/settings/library/methodology';
  static const openSource = '/settings/opensource';
  static String openSourcePackage(String name) =>
      '/settings/opensource/${Uri.encodeComponent(name)}';

  /// The Flutter engine's libraries. A hyphen keeps it apart from every
  /// package name, which cannot have one.
  static const openSourceEngine = '/settings/opensource/flutter-engine';
  static String openSourceEngineLibrary(String name) =>
      '$openSourceEngine/${Uri.encodeComponent(name)}';
}
