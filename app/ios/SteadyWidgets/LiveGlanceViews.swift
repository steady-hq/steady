import SwiftUI

// The live glucose view's look, in plain SwiftUI so the same views render
// on a Mac for previews (Preview/render.swift). The Live Activity wiring
// is in LiveGlanceWidget.swift.

/// How long ago the reading was, counting up on its own: "4:12 ago".
/// The system redraws timer text without the app or new data. Timer text
/// asks for all the width it can get, so whoever places it must bound it,
/// or it squeezes its neighbours to nothing (the curve went missing).
struct LiveAge: View {
  let state: LiveGlanceState
  let stale: Bool

  var body: some View {
    if stale || !state.hasReading {
      Text(state.staleText.isEmpty ? "No readings yet" : state.staleText)
        .lineLimit(1)
    } else if let time = state.readingTime {
      (Text(timerInterval: time...time.addingTimeInterval(12 * 3600), countsDown: false)
        + Text(" ago"))
        .monospacedDigit()
        .lineLimit(1)
    }
  }
}

/// The value in its band's colour, like Home; grey once stale.
struct LiveValue: View {
  let state: LiveGlanceState
  let stale: Bool
  let palette: SteadyPalette
  var size: CGFloat
  var weight: Font.Weight = .light

  var body: some View {
    Text(state.valueText)
      .font(.system(size: size, weight: weight))
      .monospacedDigit()
      .tracking(size > 30 ? -1 : 0)
      .foregroundColor(stale || !state.hasReading ? palette.labelTertiary : palette.forBand(state.bandValue))
      .lineLimit(1)
      .minimumScaleFactor(0.6)
  }
}

/// "Glucose 121 mg/dL, Steady" for VoiceOver.
func liveSpoken(_ state: LiveGlanceState, stale: Bool) -> String {
  guard state.hasReading else { return "Glucose, no readings yet" }
  if stale { return "Glucose \(state.valueText) \(state.unitLabel), \(state.staleText)" }
  return "Glucose \(state.valueText) \(state.unitLabel), \(state.trendLabel)"
}

/// The Lock Screen banner: the readout on the left as on Home, the last
/// three hours on the right.
struct LiveLockView: View {
  let state: LiveGlanceState
  let stale: Bool
  let palette: SteadyPalette

  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
          LiveValue(state: state, stale: stale, palette: palette, size: 44)
          if !stale, let trend = state.trendValue {
            TrendArrow(trend: trend, size: 18, weight: .medium)
              .foregroundColor(palette.labelPrimary)
              .padding(.bottom, 2)
          }
          Text(state.unitLabel)
            .font(.system(size: 13))
            .foregroundColor(palette.labelTertiary)
            .padding(.bottom, 4)
        }
        HStack(spacing: 4) {
          if !stale, state.hasReading {
            Text(detail)
              .foregroundColor(palette.labelSecondary)
            Text("·").foregroundColor(palette.labelTertiary)
          }
          LiveAge(state: state, stale: stale)
            .foregroundColor(stale ? palette.labelTertiary : palette.labelSecondary)
        }
        .font(.system(size: 13))
        .lineLimit(1)
      }
      .layoutPriority(1)
      if state.hasReading {
        Spacer(minLength: 0)
        curve
          .frame(width: Self.curveWidth, height: 52)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(liveSpoken(state, stale: stale))
  }

  static let curveWidth: CGFloat = 120

  /// "Rising, in range" without repeating what the arrow says alone.
  private var detail: String {
    [state.trendLabel, state.bandLabel.lowercased()]
      .filter { !$0.isEmpty }
      .joined(separator: ", ")
  }

  private var curve: some View {
    GlanceCurve(
      points: state.points,
      end: state.readingTime ?? Date(),
      span: 3 * 3600,
      low: state.chartLow,
      high: state.chartHigh,
      targetLow: state.targetLow,
      targetHigh: state.targetHigh,
      line: stale ? palette.labelTertiary : palette.labelPrimary.opacity(0.85),
      dot: stale ? palette.labelTertiary : palette.forBand(state.bandValue),
      bandFill: palette.rangeBandFill,
      bandEdge: palette.rangeBandEdge
    )
  }
}

/// The Dynamic Island, expanded (long press): the readout and its age on
/// top, the last three hours under it. The island is always dark.
struct LiveExpandedTop: View {
  let state: LiveGlanceState
  let stale: Bool

  private var palette: SteadyPalette { SteadyPalette(.dark) }

  var body: some View {
    HStack(alignment: .lastTextBaseline, spacing: 6) {
      LiveValue(state: state, stale: stale, palette: palette, size: 34)
      if !stale, let trend = state.trendValue {
        TrendArrow(trend: trend, size: 15, weight: .medium)
          .foregroundColor(palette.labelPrimary)
      }
      Text(state.unitLabel)
        .font(.system(size: 12))
        .foregroundColor(palette.labelTertiary)
      Spacer(minLength: 8)
      LiveAge(state: state, stale: stale)
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 120, alignment: .trailing)
        .font(.system(size: 13))
        .foregroundColor(stale ? palette.labelTertiary : palette.labelSecondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(liveSpoken(state, stale: stale))
  }
}

struct LiveExpandedCurve: View {
  let state: LiveGlanceState
  let stale: Bool

  private var palette: SteadyPalette { SteadyPalette(.dark) }

  var body: some View {
    if state.hasReading {
      GlanceCurve(
        points: state.points,
        end: state.readingTime ?? Date(),
        span: 3 * 3600,
        low: state.chartLow,
        high: state.chartHigh,
        targetLow: state.targetLow,
        targetHigh: state.targetHigh,
        line: stale ? palette.labelTertiary : palette.labelPrimary.opacity(0.85),
        dot: stale ? palette.labelTertiary : palette.forBand(state.bandValue),
        bandFill: palette.rangeBandFill,
        bandEdge: palette.rangeBandEdge
      )
      .frame(height: 44)
    }
  }
}

/// The Dynamic Island, compact, left of the camera: the value.
struct LiveCompactValue: View {
  let state: LiveGlanceState
  let stale: Bool

  var body: some View {
    LiveValue(state: state, stale: stale, palette: SteadyPalette(.dark), size: 15, weight: .semibold)
      .accessibilityLabel(liveSpoken(state, stale: stale))
  }
}

/// The Dynamic Island, compact, right of the camera: the trend, or the
/// unit once stale.
struct LiveCompactTrend: View {
  let state: LiveGlanceState
  let stale: Bool

  var body: some View {
    let palette = SteadyPalette(.dark)
    if !stale, let trend = state.trendValue {
      TrendArrow(trend: trend, size: 13, weight: .semibold)
        .foregroundColor(palette.labelPrimary)
    } else {
      Text(state.unitLabel)
        .font(.system(size: 11))
        .foregroundColor(palette.labelTertiary)
        .lineLimit(1)
    }
  }
}

/// The Apple Watch Smart Stack (and CarPlay), the small Live Activity
/// family: the last three hours fill the tile, the value and trend sit
/// over the top left and the age at the bottom left. Always dark.
struct LiveWatchView: View {
  let state: LiveGlanceState
  let stale: Bool

  private var palette: SteadyPalette { SteadyPalette(.dark) }

  var body: some View {
    ZStack(alignment: .topLeading) {
      if state.hasReading {
        GlanceCurve(
          points: state.points,
          end: state.readingTime ?? Date(),
          span: 3 * 3600,
          low: state.chartLow,
          high: state.chartHigh,
          targetLow: state.targetLow,
          targetHigh: state.targetHigh,
          line: stale ? palette.labelTertiary : palette.labelPrimary.opacity(0.55),
          dot: stale ? palette.labelTertiary : palette.forBand(state.bandValue),
          bandFill: palette.rangeBandFill,
          bandEdge: palette.rangeBandEdge,
          lineWidth: 2
        )
        // Room for the value above the curve's top and the age under it.
        .padding(.top, 22)
        .padding(.bottom, 14)
      }
      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .lastTextBaseline, spacing: 5) {
          LiveValue(state: state, stale: stale, palette: palette, size: 26, weight: .regular)
          if !stale, let trend = state.trendValue {
            TrendArrow(trend: trend, size: 15, weight: .medium)
              .foregroundColor(palette.labelPrimary)
          }
        }
        Spacer(minLength: 0)
        LiveAge(state: state, stale: stale)
          .font(.system(size: 11))
          .foregroundColor(palette.labelSecondary)
          .frame(maxWidth: 140, alignment: .leading)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .padding(.horizontal, 4)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(liveSpoken(state, stale: stale))
  }
}
