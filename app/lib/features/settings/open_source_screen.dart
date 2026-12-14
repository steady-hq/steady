import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../app/dependencies.dart';
import '../../app/links.dart';
import '../../app/routes.dart';
import '../shell/page.dart';

/// Settings > Open-source software: a plain list of what the app is
/// built with. Steady itself, every package built into it, and the
/// Flutter engine's libraries one level down. Tapping one shows its
/// license.
class OpenSourceScreen extends StatelessWidget {
  const OpenSourceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return BlocBuilder<OpenSourceCubit, OpenSourceState>(
      builder: (context, state) {
        final catalog = state.catalog;
        return SteadyPage(
          title: OpenSourceCopy.title,
          children: [
            BodyText(OpenSourceCopy.intro),
            SizedBox(height: t.space.l),
            if (!state.loaded)
              const LoadingState()
            else if (catalog == null)
              const _Failed()
            else ...[
              GroupedSection(
                header: OpenSourceCopy.steadyName,
                footer: OpenSourceCopy.contentNote,
                children: [
                  GroupedRow(
                    key: const Key('opensource.steady'),
                    title: OpenSourceCopy.steadySource,
                    trailing: const _Trailing(OpenSourceCopy.steadyLicense),
                    onTap: () =>
                        AppScope.of(context).openUrl(SteadyLinks.source),
                  ),
                ],
              ),
              SizedBox(height: t.space.xxl),
              _ComponentList(
                key: const Key('opensource.list'),
                header: OpenSourceCopy.packagesHeader,
                footer: OpenSourceCopy.packagesFooter,
                components: catalog.packages,
                route: Routes.openSourcePackage,
              ),
              if (catalog.engine.isNotEmpty) ...[
                SizedBox(height: t.space.xxl),
                GroupedSection(
                  header: OpenSourceCopy.engineHeader,
                  footer: OpenSourceCopy.engineFooter,
                  children: [
                    GroupedRow(
                      key: const Key('opensource.engine'),
                      title: OpenSourceCopy.engineRow,
                      trailing: _Trailing(
                        OpenSourceCopy.libraries(catalog.engine.length),
                      ),
                      onTap: () => context.push(Routes.openSourceEngine),
                    ),
                  ],
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// The libraries that come with the Flutter engine, A to Z.
class OpenSourceEngineScreen extends StatelessWidget {
  const OpenSourceEngineScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return BlocBuilder<OpenSourceCubit, OpenSourceState>(
      builder: (context, state) {
        final catalog = state.catalog;
        return SteadyPage(
          title: OpenSourceCopy.engineTitle,
          children: [
            BodyText(OpenSourceCopy.engineIntro),
            SizedBox(height: t.space.l),
            if (!state.loaded)
              const LoadingState()
            else if (catalog == null)
              const _Failed()
            else
              _ComponentList(
                key: const Key('opensource.engineList'),
                components: catalog.engine,
                route: Routes.openSourceEngineLibrary,
              ),
          ],
        );
      },
    );
  }
}

/// One component: its license, then each distinct license text once, with
/// who holds the rights.
class OpenSourcePackageScreen extends StatelessWidget {
  const OpenSourcePackageScreen({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final small = t.type.footnote.copyWith(color: t.colors.labelSecondary);
    return BlocBuilder<OpenSourceCubit, OpenSourceState>(
      builder: (context, state) {
        final package = state.catalog?.byName(name);
        return SteadyPage(
          title: name,
          children: [
            if (!state.loaded)
              const LoadingState()
            else if (package == null)
              const EmptyState(
                key: Key('opensource.missing'),
                title: OpenSourceCopy.failed,
                message: OpenSourceCopy.failedBody,
              )
            else ...[
              Text(
                package.kind.label,
                key: const Key('opensource.kind'),
                style: t.type.headline.copyWith(color: t.colors.labelPrimary),
              ),
              if (package.alsoKinds.isNotEmpty) ...[
                SizedBox(height: t.space.xxs),
                Text(
                  OpenSourceCopy.also(package.alsoKinds),
                  style: t.type.subhead.copyWith(
                    color: t.colors.labelSecondary,
                  ),
                ),
              ],
              for (final (i, license) in package.licenses.indexed) ...[
                SizedBox(height: t.space.l),
                Panel(
                  key: Key('opensource.license.$i'),
                  padding: EdgeInsets.all(t.space.l),
                  children: [
                    // One block: a Panel rules off each of its children.
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (license.holders.isNotEmpty)
                          Text(
                            license.holders.join('\n'),
                            style: small.copyWith(color: t.colors.labelPrimary),
                          ),
                        if (license.holders.isNotEmpty &&
                            license.terms.isNotEmpty)
                          SizedBox(height: t.space.m),
                        if (license.terms.isNotEmpty)
                          Text(license.terms, style: small),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// A grouped list of components, each with its license, opening its text.
class _ComponentList extends StatelessWidget {
  const _ComponentList({
    super.key,
    this.header,
    this.footer,
    required this.components,
    required this.route,
  });

  final String? header;
  final String? footer;
  final List<OpenSourcePackage> components;
  final String Function(String name) route;

  @override
  Widget build(BuildContext context) => GroupedSection(
    header: header,
    footer: footer,
    children: [
      for (final p in components)
        GroupedRow(
          key: Key('opensource.package.${p.name}'),
          title: p.name,
          trailing: _Trailing(p.kind.label),
          onTap: () => context.push(route(p.name)),
        ),
    ],
  );
}

class _Trailing extends StatelessWidget {
  const _Trailing(this.value);

  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: GroupedValue(value)),
      const SizedBox(width: 8),
      const GroupedChevron(),
    ],
  );
}

class _Failed extends StatelessWidget {
  const _Failed();

  @override
  Widget build(BuildContext context) => const EmptyState(
    key: Key('opensource.failed'),
    title: OpenSourceCopy.failed,
    message: OpenSourceCopy.failedBody,
  );
}
