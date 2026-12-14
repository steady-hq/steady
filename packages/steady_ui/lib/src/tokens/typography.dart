import 'package:flutter/widgets.dart';

/// Type tokens. Styles carry no color; components apply color tokens.
///
/// `CupertinoSystemText` and `CupertinoSystemDisplay` resolve to SF Pro on
/// iOS; on Android the engine falls back to the system font (Roboto).
@immutable
class SteadyType {
  const SteadyType._({
    required this.glucoseHero,
    required this.statLarge,
    required this.largeTitle,
    required this.title1,
    required this.title2,
    required this.statValue,
    required this.headline,
    required this.body,
    required this.subhead,
    required this.subheadEmphasis,
    required this.footnote,
    required this.caption,
    required this.micro,
    required this.tabLabel,
  });

  static const _text = 'CupertinoSystemText';
  static const _display = 'CupertinoSystemDisplay';
  static const _tabular = [FontFeature.tabularFigures()];

  static const standard = SteadyType._(
    glucoseHero: TextStyle(
      fontFamily: _display,
      fontSize: 88,
      height: 0.85,
      fontWeight: FontWeight.w200,
      letterSpacing: -3.5,
      fontFeatures: _tabular,
    ),
    statLarge: TextStyle(
      fontFamily: _display,
      fontSize: 56,
      height: 0.9,
      fontWeight: FontWeight.w200,
      letterSpacing: -1.7,
      fontFeatures: _tabular,
    ),
    largeTitle: TextStyle(
      fontFamily: _display,
      fontSize: 34,
      height: 41 / 34,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.7,
    ),
    title1: TextStyle(
      fontFamily: _display,
      fontSize: 28,
      height: 34 / 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
    ),
    title2: TextStyle(
      fontFamily: _display,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    ),
    statValue: TextStyle(
      fontFamily: _display,
      fontSize: 22,
      height: 28 / 22,
      fontWeight: FontWeight.w400,
      fontFeatures: _tabular,
    ),
    headline: TextStyle(
      fontFamily: _text,
      fontSize: 17,
      height: 22 / 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    ),
    body: TextStyle(
      fontFamily: _text,
      fontSize: 17,
      height: 22 / 17,
      fontWeight: FontWeight.w400,
      letterSpacing: -0.2,
    ),
    subhead: TextStyle(
      fontFamily: _text,
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w400,
      letterSpacing: -0.1,
    ),
    subheadEmphasis: TextStyle(
      fontFamily: _text,
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.1,
    ),
    footnote: TextStyle(
      fontFamily: _text,
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w400,
      fontFeatures: _tabular,
    ),
    caption: TextStyle(
      fontFamily: _text,
      fontSize: 12,
      height: 16 / 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.7,
    ),
    micro: TextStyle(
      fontFamily: _text,
      fontSize: 11,
      height: 13 / 11,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.4,
      fontFeatures: _tabular,
    ),
    tabLabel: TextStyle(
      fontFamily: _text,
      fontSize: 10,
      height: 12 / 10,
      fontWeight: FontWeight.w500,
    ),
  );

  /// Current reading. Its text scale is capped at [heroMaxScale].
  final TextStyle glucoseHero;
  final TextStyle statLarge;
  final TextStyle largeTitle;
  final TextStyle title1;
  final TextStyle title2;
  final TextStyle statValue;
  final TextStyle headline;
  final TextStyle body;
  final TextStyle subhead;
  final TextStyle subheadEmphasis;
  final TextStyle footnote;

  /// Section headers. Render the text in upper case.
  final TextStyle caption;

  /// Axis and metric labels.
  final TextStyle micro;
  final TextStyle tabLabel;

  static const heroMaxScale = 1.3;

  /// Large titles grow with the text size only this far, as on iOS, so a
  /// one-word title like "Settings" never breaks in the middle.
  static const largeTitleMaxScale = 1.5;

  /// Text in compact controls (segments, sheet bar buttons) grows only
  /// this far; past it the control would no longer fit its row.
  static const controlMaxScale = 1.6;

  /// From this text scale on (past the largest standard size, into the
  /// accessibility sizes) rows put a wide value under their title instead
  /// of beside it.
  static const stackAtScale = 1.4;

  /// How tall one line of [style] is at the context's text size.
  static double lineHeightOf(BuildContext context, TextStyle style) {
    final size = style.fontSize ?? 17;
    return MediaQuery.textScalerOf(context).scale(size) * (style.height ?? 1.2);
  }

  /// Whether the text size is one of the accessibility sizes.
  static bool isLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) / 10 >= stackAtScale;

  SteadyType lerp(SteadyType other, double t) {
    TextStyle l(TextStyle a, TextStyle b) => TextStyle.lerp(a, b, t)!;
    return SteadyType._(
      glucoseHero: l(glucoseHero, other.glucoseHero),
      statLarge: l(statLarge, other.statLarge),
      largeTitle: l(largeTitle, other.largeTitle),
      title1: l(title1, other.title1),
      title2: l(title2, other.title2),
      statValue: l(statValue, other.statValue),
      headline: l(headline, other.headline),
      body: l(body, other.body),
      subhead: l(subhead, other.subhead),
      subheadEmphasis: l(subheadEmphasis, other.subheadEmphasis),
      footnote: l(footnote, other.footnote),
      caption: l(caption, other.caption),
      micro: l(micro, other.micro),
      tabLabel: l(tabLabel, other.tabLabel),
    );
  }
}
