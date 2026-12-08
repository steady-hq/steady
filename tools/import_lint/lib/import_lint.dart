/// Import-boundary rules for the Steady monorepo.
///
/// The architecture depends on these staying true:
/// * steady_core and steady_features are pure Dart (no Flutter), so all
///   logic runs under `dart test`.
/// * Feature UI in `app/lib/features/` talks only to steady_features and
///   steady_ui, never to persistence or data sources directly. Wiring
///   happens in the composition root (`app/lib/app/`).
/// * Sources and data depend on steady_core ports, not on each other.
library;

final _flutter = RegExp(
  r'^(package:flutter/|package:flutter_test/|dart:ui$|package:cupertino_ui/|package:material_ui/)',
);
final _features = RegExp(r'^package:steady_features/');
final _data = RegExp(r'^package:steady_data/');
final _ui = RegExp(r'^package:steady_ui/');
final _anySource = RegExp(r'^package:source_[a-z0-9_]+/');
final _anySteady = RegExp(r'^package:steady_[a-z0-9_]+/');

class Rule {
  const Rule(this.pathPrefix, this.forbidden, this.reason);

  /// Repo-relative path prefix the rule applies to.
  final String pathPrefix;
  final List<RegExp> forbidden;
  final String reason;
}

final rules = <Rule>[
  Rule('packages/steady_core/', [
    _flutter,
    _anySteady,
    _anySource,
  ], 'steady_core is pure Dart and depends on nothing else in the repo'),
  Rule('packages/rating_moments/', [
    _flutter,
    _anySteady,
    _anySource,
  ], 'rating_moments is standalone pure Dart, so it can be lifted out'),
  Rule('packages/steady_features/', [
    _flutter,
    _data,
    _ui,
    _anySource,
  ], 'steady_features is pure Dart and may only use steady_core'),
  Rule('packages/steady_data/', [
    _features,
    _ui,
    _anySource,
  ], 'steady_data implements steady_core ports only'),
  Rule('packages/steady_ui/', [
    _features,
    _data,
    _anySource,
  ], 'the design system is presentational and knows no features or data'),
  Rule('packages/sources/', [
    _features,
    _data,
    _ui,
    _anySource,
  ], 'a source depends on steady_core only, never on another source'),
  Rule(
    'app/lib/features/',
    [_data, _anySource],
    'feature UI uses steady_features and steady_ui; wiring lives in app/lib/app/',
  ),
];

class Violation {
  const Violation(this.path, this.line, this.uri, this.reason);
  final String path;
  final int line;
  final String uri;
  final String reason;

  @override
  String toString() => '$path:$line imports $uri ($reason)';
}

final _directive = RegExp(
  r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

/// Checks one file. [path] is repo-relative with forward slashes;
/// [ownPackage] is the name of the package the file belongs to, which may
/// always import itself.
List<Violation> checkFile(String path, String content, String ownPackage) {
  final applicable = rules.where((r) => path.startsWith(r.pathPrefix)).toList();
  if (applicable.isEmpty) return const [];
  final out = <Violation>[];
  for (final m in _directive.allMatches(content)) {
    final uri = m.group(1)!;
    if (uri.startsWith('package:$ownPackage/')) continue;
    for (final rule in applicable) {
      if (rule.forbidden.any((re) => re.hasMatch(uri))) {
        final line = '\n'.allMatches(content.substring(0, m.start)).length + 1;
        out.add(Violation(path, line, uri, rule.reason));
        break;
      }
    }
  }
  return out;
}
