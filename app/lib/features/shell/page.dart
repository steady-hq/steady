import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:steady_ui/steady_ui.dart';

import '../../l10n/gen/app_localizations.dart';

/// The shell's page frame: themed ground, safe area, an optional back
/// button, a large title and scrolling content with the standard gutter.
class SteadyPage extends StatefulWidget {
  const SteadyPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.showBack = true,
    this.leading,
    this.bottom,
    this.quietTitle = false,
    this.semanticTitle,
    this.glow,
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final bool showBack;

  /// Replaces the back button, e.g. with Cancel.
  final Widget? leading;

  /// Pinned below the scrolling content, e.g. a primary button.
  final Widget? bottom;

  /// Shows the title as a small caption line; see [NavHeader.quiet].
  final bool quietTitle;
  final String? semanticTitle;

  /// The colour of the soft wash behind the top of the page; null for the
  /// neutral one.
  final Color? glow;

  @override
  State<SteadyPage> createState() => _SteadyPageState();
}

class _SteadyPageState extends State<SteadyPage> {
  final _scroll = ScrollController();

  /// True once the title row has scrolled away: a back button then stays
  /// at the top corner, so a long page never needs scrolling back up.
  bool _pinned = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final pinned = _scroll.offset > 44;
    if (pinned != _pinned) setState(() => _pinned = pinned);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final t = context.steady;
    final l = AppLocalizations.of(context);
    // Whether this page's own route has one under it. Asked of the route,
    // not the router, so the answer never changes while a page is pushed
    // over this one or popped off it: no back button flashes on the page
    // underneath.
    final route = ModalRoute.of(context);
    final canGoBack = route?.impliesAppBarDismissal ?? false;
    final hasBack = w.showBack && canGoBack;
    NavBackButton backButton(Key key) => NavBackButton(
      key: key,
      semanticLabel: l.commonBack,
      onPressed: () => Navigator.of(context).maybePop(),
    );
    final back =
        w.leading ?? (hasBack ? backButton(const Key('page.back')) : null);
    return ColoredBox(
      color: t.colors.background,
      child: Stack(
        children: [
          // Every page has the wash in its corner: the colour of the
          // current reading on Home, a neutral one everywhere else.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GlowBackdrop(
              color: w.glow ?? t.colors.glucoseInRange,
              neutral: w.glow == null,
            ),
          ),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              // Only closes the keyboard; a screen reader should not find
              // an unnamed page-sized button here.
              excludeFromSemantics: true,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: _content(context, back),
            ),
          ),
          if (hasBack && w.leading == null)
            // Content fades out under the pinned back button instead of
            // running into it.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.paddingOf(context).top + 52,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _pinned ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0, 0.7, 1],
                        colors: [
                          t.colors.background.withValues(alpha: 0.92),
                          t.colors.background.withValues(alpha: 0.8),
                          t.colors.background.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (hasBack && w.leading == null)
            Positioned(
              top: 0,
              left: t.space.l - 5,
              child: SafeArea(
                bottom: false,
                child: IgnorePointer(
                  ignoring: !_pinned,
                  child: ExcludeSemantics(
                    excluding: !_pinned,
                    child: AnimatedOpacity(
                      opacity: _pinned ? 1 : 0,
                      duration: const Duration(milliseconds: 150),
                      // Opaque under the glass fill, so the text
                      // scrolling beneath does not show through.
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: t.colors.background,
                              shape: BoxShape.circle,
                            ),
                          ),
                          backButton(const Key('page.back.pinned')),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, Widget? back) {
    final w = widget;
    final t = context.steady;
    // At the accessibility text sizes a pinned button would cover much of
    // the screen: it scrolls with the page instead, at its end.
    final pinned = w.bottom != null && !SteadyType.isLargeText(context);
    final inline = w.bottom != null && !pinned;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ListView(
                    key: const Key('page.scroll'),
                    controller: _scroll,
                    // Scrolling or tapping outside a text field puts the
                    // keyboard away.
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      t.space.l,
                      t.space.s,
                      t.space.l,
                      t.space.xxxl,
                    ),
                    children: [
                      NavHeader(
                        title: w.title,
                        actions: w.actions,
                        quiet: w.quietTitle,
                        semanticTitle: w.semanticTitle,
                        leading: back,
                      ),
                      SizedBox(height: t.space.l),
                      ...w.children,
                      if (inline) ...[SizedBox(height: t.space.xl), w.bottom!],
                    ],
                  ),
                ),
                // With a pinned button below, the list fades into it
                // instead of being cut off flat.
                if (pinned)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: t.space.l,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              t.colors.background.withValues(alpha: 0),
                              t.colors.background,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (pinned)
            SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  t.space.l,
                  t.space.s,
                  t.space.l,
                  t.space.l,
                ),
                child: w.bottom,
              ),
            ),
        ],
      ),
    );
  }
}

/// A block of body text in the secondary label color.
class BodyText extends StatelessWidget {
  const BodyText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    return Padding(
      padding: EdgeInsets.only(bottom: t.space.m),
      child: Text(
        text,
        style: t.type.body.copyWith(color: t.colors.labelSecondary),
      ),
    );
  }
}
