import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:steady_core/steady_core.dart'
    show GlucoseUnit, TargetRange, Trend;
import 'package:steady_features/steady_features.dart';
import 'package:steady_ui/steady_ui.dart' hide GlucoseUnit;

import '../../app/routes.dart';
import '../../l10n/gen/app_localizations.dart';
import '../sources/source_list.dart';

/// First run: welcome, disclaimer, units, then connect a source. Finishing
/// a source's setup completes onboarding and the router moves to Today.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    return BlocBuilder<OnboardingCubit, OnboardingState>(
      builder: (context, state) {
        final cubit = context.read<OnboardingCubit>();
        final (title, body, action) = switch (state.step) {
          // The welcome also says what the app shows, so the first run
          // has one screen less before the disclaimer.
          OnboardingStep.welcome => (
            l.welcomeTitle,
            <Widget>[
              Text(
                l.welcomeTagline,
                style: t.type.title2.copyWith(color: t.colors.labelPrimary),
              ),
              // At large text the rows need the room more than the picture.
              if (MediaQuery.textScalerOf(context).scale(10) / 10 < 1.3) ...[
                SizedBox(height: t.space.l),
                const SampleCurve(key: Key('onboarding.curve'), height: 160),
              ],
              SizedBox(height: t.space.l),
              FeatureRow(
                glyph: SteadyGlyph.today,
                title: l.tourDayTitle,
                body: l.tourDayBody,
              ),
              FeatureRow(
                glyph: SteadyGlyph.plus,
                title: l.tourLogTitle,
                body: l.tourLogBody,
              ),
              FeatureRow(
                glyph: SteadyGlyph.insights,
                title: l.tourInsightsTitle,
                body: l.tourInsightsBody,
              ),
              FeatureRow(
                glyph: SteadyGlyph.learn,
                title: l.tourReadsTitle,
                body: l.tourReadsBody,
              ),
              SizedBox(height: t.space.l),
              Text(
                l.welcomeFootnote,
                style: t.type.footnote.copyWith(color: t.colors.labelTertiary),
              ),
            ],
            PrimaryButton(
              key: const Key('onboarding.start'),
              label: l.welcomeStart,
              onPressed: cubit.start,
            ),
          ),
          OnboardingStep.disclaimer => (
            l.disclaimerTitle,
            <Widget>[
              FeatureRow(
                glyph: SteadyGlyph.history,
                title: l.disclaimerViewerTitle,
                body: l.disclaimerBody1,
              ),
              FeatureRow(
                glyph: SteadyGlyph.warning,
                title: l.disclaimerDeviceTitle,
                body: l.disclaimerBody2,
              ),
              FeatureRow(
                glyph: SteadyGlyph.shield,
                title: l.disclaimerPrivateTitle,
                body: l.disclaimerBody3,
              ),
            ],
            PrimaryButton(
              key: const Key('onboarding.accept'),
              label: l.disclaimerAccept,
              onPressed: cubit.acceptDisclaimer,
            ),
          ),
          OnboardingStep.units => (
            l.unitsTitle,
            <Widget>[
              _Body(l.unitsBody),
              SizedBox(height: t.space.l),
              Semantics(
                label: l.unitsPreviewLabel,
                child: GlucoseReadoutView(
                  key: const Key('onboarding.units.preview'),
                  readout: GlucoseReadout(
                    value: state.unit.format(112),
                    unitLabel: ShellCopy.unitName(state.unit),
                    trend: TrendArrow.steady,
                    trendLabel: TodayCopy.trend(Trend.flat),
                    band: GlucoseBand.inRange,
                  ),
                ),
              ),
              SizedBox(height: t.space.xl),
              SegmentedPicker<GlucoseUnit>(
                key: const Key('onboarding.units'),
                semanticLabel: l.unitsPickerLabel,
                options: [
                  for (final u in GlucoseUnit.values)
                    SegmentOption(u, ShellCopy.unitName(u)),
                ],
                selected: state.unit,
                onChanged: cubit.selectUnit,
              ),
              SizedBox(height: t.space.m),
              Text(
                l.unitsRangePreview(
                  ShellCopy.range(TargetRange.standard, state.unit),
                ),
                style: t.type.footnote.copyWith(color: t.colors.labelTertiary),
              ),
            ],
            PrimaryButton(
              key: const Key('onboarding.units.continue'),
              label: l.commonContinue,
              onPressed: cubit.confirmUnit,
            ),
          ),
          OnboardingStep.source => (
            l.sourceTitle,
            <Widget>[
              _Body(l.sourceBody),
              SizedBox(height: t.space.s),
              SourceList(
                onTap: (row) => context.push(Routes.welcomeSetup(row.id.value)),
              ),
            ],
            null,
          ),
        };
        return ColoredBox(
          color: t.colors.background,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: GlowBackdrop(color: t.colors.inRangeAccent),
              ),
              Positioned.fill(
                child: _page(context, state, title, body, action),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _page(
    BuildContext context,
    OnboardingState state,
    String title,
    List<Widget> body,
    Widget? action,
  ) {
    final t = context.steady;
    final l = AppLocalizations.of(context);
    final cubit = context.read<OnboardingCubit>();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: t.space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 44,
              child: Row(
                children: [
                  if (state.step != OnboardingStep.welcome)
                    Transform.translate(
                      offset: const Offset(-5, 0),
                      child: NavBackButton(
                        key: const Key('onboarding.back'),
                        semanticLabel: l.commonBack,
                        onPressed: cubit.back,
                      ),
                    ),
                  const Spacer(),
                  StepDots(count: OnboardingState.count, index: state.index),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                // Room under the last line, so it never sits on the button.
                padding: EdgeInsets.only(top: t.space.xl, bottom: t.space.l),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      key: const Key('onboarding.title'),
                      style: t.type.largeTitle.copyWith(
                        color: t.colors.labelPrimary,
                      ),
                    ),
                  ),
                  SizedBox(height: t.space.l),
                  ...body,
                ],
              ),
            ),
            if (action != null)
              Padding(
                padding: EdgeInsets.only(top: t.space.s, bottom: t.space.l),
                child: action,
              ),
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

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
