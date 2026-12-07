import SwiftUI

// The widgets' look, in plain SwiftUI so the same views also render on a
// Mac for previews (Preview/render.swift). Colours are the steady_ui
// tokens (packages/steady_ui/lib/src/tokens/colors.dart).

/// One widget's worth of state: the snapshot and the moment it shows.
struct GlanceFrame {
  let glance: Glance?
  let date: Date

  var moment: Glance.Moment? { glance?.moment(at: date) }
  var isStale: Bool { glance == nil || (moment?.isStale ?? glance!.isStale) }
  var hasValue: Bool { glance?.readingTime != nil }
  var valueText: String { glance?.valueText ?? "--" }
  var unitLabel: String { glance?.unitLabel ?? "" }
  var trend: Glance.Trend? { isStale ? nil : glance?.trend }
  var ageText: String { moment?.ageText ?? "Open Steady to start" }

  /// "Glucose 121 mg/dL, Steady, 5 min ago" for VoiceOver.
  var spoken: String {
    guard let g = glance, hasValue else { return "Glucose, \(ageText)" }
    let trendWords = isStale ? "" : ", \(g.trendLabel)"
    return "Glucose \(g.valueText) \(g.unitLabel)\(trendWords), \(ageText)"
  }
}

struct SteadyPalette {
  let dark: Bool

  init(_ scheme: ColorScheme) { dark = scheme == .dark }

  var background: Color { dark ? Color(hex: 0x000000) : Color(hex: 0xFFFFFF) }
  var labelPrimary: Color { dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x000000) }
  var labelSecondary: Color { dark ? Color(hex: 0xAEAEB2) : Color(hex: 0x3C3C43) }
  var labelTertiary: Color { dark ? Color(hex: 0x8E8E93) : Color(hex: 0x6C6C70) }
  var inRangeAccent: Color { dark ? Color(hex: 0x3DD6A3) : Color(hex: 0x168A62) }
  var rangeBandFill: Color { dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04) }
  var rangeBandEdge: Color { dark ? Color.white.opacity(0.18) : Color.black.opacity(0.2) }

  func forBand(_ band: Glance.Band?) -> Color {
    switch band {
    case .veryLow: return dark ? Color(hex: 0xC7281E) : Color(hex: 0xA3000F)
    case .low: return dark ? Color(hex: 0xFF6961) : Color(hex: 0xD70015)
    case .high: return dark ? Color(hex: 0xFFB340) : Color(hex: 0xC96A00)
    case .veryHigh: return dark ? Color(hex: 0xD9822B) : Color(hex: 0x8F4A00)
    case .inRange, .none: return labelPrimary
    }
  }

  /// The wash colour, as on Home: green in range, the band's colour out
  /// of it, grey without a fresh reading.
  func wash(_ model: GlanceFrame) -> (Color, Double) {
    guard !model.isStale, let band = model.glance?.band else {
      return (dark ? Color(hex: 0xF5F5F7) : Color(hex: 0x000000), dark ? 0.16 : 0.06)
    }
    let color = band == .inRange ? inRangeAccent : forBand(band)
    return (color, dark ? 0.22 : 0.14)
  }

  func value(_ model: GlanceFrame) -> Color {
    model.isStale ? labelTertiary : forBand(model.glance?.band)
  }
}

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255
    )
  }
}

/// The corner wash from Home: a soft glow of the reading's colour from the
/// top left, fading out before any edge.
struct CornerWash: View {
  let color: Color
  let strength: Double

  var body: some View {
    GeometryReader { geo in
      RadialGradient(
        colors: [
          color.opacity(strength),
          color.opacity(strength * 0.35),
          color.opacity(0),
        ],
        center: UnitPoint(x: 0.2, y: 0),
        startRadius: 0,
        endRadius: max(geo.size.width, geo.size.height) * 0.98
      )
    }
  }
}

/// The trend arrow: pointing right when steady, tilting up or down.
struct TrendArrow: View {
  let trend: Glance.Trend
  var size: CGFloat = 15
  var weight: Font.Weight = .regular

  var body: some View {
    Image(systemName: "arrow.right")
      .font(.system(size: size, weight: weight))
      .rotationEffect(.degrees(trend.angle))
      .accessibilityHidden(true)
  }
}

/// A small chart of [points] over the [span] that ends at [end]: the
/// target range as a quiet band, the curve, and a dot on the newest
/// reading. Gaps over 20 minutes break the line; a gap of up to 30
/// minutes into the newest half hour is bridged with a dashed line, as on
/// Home, because cloud history (LibreLinkUp) trails the current value.
struct GlanceCurve: View {
  let points: [Glance.Point]
  let end: Date
  let span: TimeInterval
  let low: Double
  let high: Double
  let targetLow: Double
  let targetHigh: Double
  let line: Color
  let dot: Color
  let bandFill: Color
  let bandEdge: Color
  var lineWidth: CGFloat = 1.6
  var showBand = true

  private static let maxGap: TimeInterval = 20 * 60
  private static let catchUpGap: TimeInterval = 30 * 60

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      let start = end.addingTimeInterval(-span)
      let range = max(high - low, 1)
      let x = { (t: Date) in CGFloat(t.timeIntervalSince(start) / span) * w }
      let y = { (v: Double) in CGFloat((high - min(max(v, low), high)) / range) * h }
      let shown = points.filter { $0.time >= start && $0.time <= end }

      ZStack(alignment: .topLeading) {
        if showBand {
          let top = y(targetHigh), bottom = y(targetLow)
          Rectangle()
            .fill(bandFill)
            .frame(width: w, height: max(bottom - top, 0))
            .offset(y: top)
          Path { p in
            for edge in [top, bottom] {
              p.move(to: CGPoint(x: 0, y: edge))
              p.addLine(to: CGPoint(x: w, y: edge))
            }
          }
          .stroke(bandEdge, style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
        }
        let newest = shown.last?.time
        Path { p in
          var previous: Date?
          for point in shown {
            let at = CGPoint(x: x(point.time), y: y(point.mgdl))
            if let prev = previous, point.time.timeIntervalSince(prev) <= Self.maxGap {
              p.addLine(to: at)
            } else {
              p.move(to: at)
            }
            previous = point.time
          }
        }
        .stroke(line, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        Path { p in
          for (a, b) in zip(shown, shown.dropFirst())
          where Self.bridges(a.time, b.time, newest: newest) {
            p.move(to: CGPoint(x: x(a.time), y: y(a.mgdl)))
            p.addLine(to: CGPoint(x: x(b.time), y: y(b.mgdl)))
          }
        }
        .stroke(line, style: StrokeStyle(lineWidth: lineWidth, dash: [lineWidth * 2, lineWidth * 2]))
        if let last = shown.last {
          Circle()
            .fill(dot)
            .frame(width: lineWidth * 3, height: lineWidth * 3)
            .position(x: x(last.time), y: y(last.mgdl))
        }
      }
    }
    .accessibilityHidden(true)
  }

  /// Whether a dashed bridge leads from [previous] to [time]: a gap too
  /// long for the line but short enough, into the newest half hour.
  static func bridges(_ previous: Date, _ time: Date, newest: Date?) -> Bool {
    let gap = time.timeIntervalSince(previous)
    guard let newest, gap > maxGap, gap <= catchUpGap else { return false }
    return newest.timeIntervalSince(time) <= catchUpGap
  }
}

/// Home Screen, small: the value and trend like Home's readout, the age,
/// and the last three hours.
struct SmallGlanceView: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .lastTextBaseline, spacing: 6) {
        Text(model.valueText)
          .font(.system(size: 46, weight: .light))
          .monospacedDigit()
          .tracking(-1.2)
          .foregroundColor(palette.value(model))
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        VStack(alignment: .leading, spacing: 2) {
          if let trend = model.trend {
            TrendArrow(trend: trend, size: 14, weight: .medium)
              .foregroundColor(palette.labelPrimary)
          }
          Text(model.unitLabel)
            .font(.system(size: 11))
            .foregroundColor(palette.labelTertiary)
            .lineLimit(1)
        }
        .padding(.bottom, 5)
      }
      Spacer(minLength: 8)
      if let g = model.glance, model.hasValue {
        curve(g)
          .frame(maxWidth: .infinity)
          .frame(height: 44)
      }
      Spacer(minLength: 8)
      Text(model.ageText)
        .font(.system(size: 12))
        .foregroundColor(model.isStale ? palette.labelTertiary : palette.labelSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }

  private func curve(_ g: Glance) -> some View {
    GlanceCurve(
      points: g.last3Hours,
      end: model.date,
      span: 3 * 3600,
      low: g.chartLow,
      high: g.chartHigh,
      targetLow: g.targetLow,
      targetHigh: g.targetHigh,
      line: model.isStale ? palette.labelTertiary : palette.labelPrimary.opacity(0.85),
      dot: palette.value(model),
      bandFill: palette.rangeBandFill,
      bandEdge: palette.rangeBandEdge
    )
  }
}

/// Home Screen, medium: the readout on the left, the last twelve hours on
/// the right.
struct MediumGlanceView: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      VStack(alignment: .leading, spacing: 0) {
        Text(model.valueText)
          .font(.system(size: 52, weight: .light))
          .monospacedDigit()
          .tracking(-1.5)
          .foregroundColor(palette.value(model))
          .minimumScaleFactor(0.6)
          .lineLimit(1)
        HStack(spacing: 4) {
          if let trend = model.trend {
            TrendArrow(trend: trend, size: 12, weight: .medium)
          }
          Text(model.isStale ? model.unitLabel : "\(model.glance?.trendLabel ?? "") · \(model.unitLabel)")
            .lineLimit(1)
        }
        .font(.system(size: 13))
        .foregroundColor(model.isStale ? palette.labelTertiary : palette.labelPrimary)
        Spacer(minLength: 6)
        if !model.isStale, let band = model.glance?.bandLabel, !band.isEmpty {
          Text(band)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(palette.labelSecondary)
        }
        Text(model.ageText)
          .font(.system(size: 12))
          .foregroundColor(model.isStale ? palette.labelTertiary : palette.labelSecondary)
          .lineLimit(2)
          .minimumScaleFactor(0.8)
      }
      .frame(width: 118, alignment: .leading)

      if let g = model.glance, model.hasValue {
        VStack(alignment: .trailing, spacing: 4) {
          Text("12 h")
            .font(.system(size: 11))
            .foregroundColor(palette.labelTertiary)
          GlanceCurve(
            points: g.last12Hours,
            end: model.date,
            span: 12 * 3600,
            low: g.chartLow,
            high: g.chartHigh,
            targetLow: g.targetLow,
            targetHigh: g.targetHigh,
            line: model.isStale ? palette.labelTertiary : palette.labelPrimary.opacity(0.85),
            dot: palette.value(model),
            bandFill: palette.rangeBandFill,
            bandEdge: palette.rangeBandEdge,
            lineWidth: 1.4
          )
        }
      } else {
        Spacer()
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }
}

/// Lock Screen, rectangular: value, trend and age on one line, the last
/// three hours under it. Drawn in the system's tint, like other Lock
/// Screen widgets.
struct RectangularGlanceView: View {
  let model: GlanceFrame

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(model.valueText)
          .font(.system(size: 22, weight: .semibold))
          .monospacedDigit()
        if let trend = model.trend {
          TrendArrow(trend: trend, size: 13, weight: .semibold)
        }
        Text(model.unitLabel)
          .font(.system(size: 11))
          .opacity(0.7)
        Spacer(minLength: 2)
        Text(model.ageText)
          .font(.system(size: 11))
          .opacity(0.7)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .opacity(model.isStale ? 0.6 : 1)
      if let g = model.glance, model.hasValue {
        GlanceCurve(
          points: g.last3Hours,
          end: model.date,
          span: 3 * 3600,
          low: g.chartLow,
          high: g.chartHigh,
          targetLow: g.targetLow,
          targetHigh: g.targetHigh,
          line: .primary.opacity(model.isStale ? 0.5 : 1),
          dot: .primary,
          bandFill: .primary.opacity(0.12),
          bandEdge: .primary.opacity(0.3),
          lineWidth: 1.5
        )
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }
}

/// Lock Screen, circular: the value with the trend under it.
struct CircularGlanceView: View {
  let model: GlanceFrame

  var body: some View {
    VStack(spacing: 0) {
      Text(model.valueText)
        .font(.system(size: 20, weight: .semibold))
        .monospacedDigit()
        .minimumScaleFactor(0.5)
        .lineLimit(1)
      if let trend = model.trend {
        TrendArrow(trend: trend, size: 11, weight: .bold)
      } else {
        Text(model.unitLabel)
          .font(.system(size: 8))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
      }
    }
    .padding(.horizontal, 4)
    .opacity(model.isStale ? 0.6 : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }
}

/// Lock Screen, inline over the clock: "121 mg/dL → · 5 min ago".
struct InlineGlanceView: View {
  let model: GlanceFrame

  var body: some View {
    Text(inlineText)
      .accessibilityLabel(model.spoken)
  }

  private var inlineText: String {
    guard model.hasValue else { return model.ageText }
    let arrow: String
    switch model.trend {
    case .risingFast: arrow = " ↑"
    case .rising: arrow = " ↗"
    case .flat: arrow = " →"
    case .falling: arrow = " ↘"
    case .fallingFast: arrow = " ↓"
    case .none: arrow = ""
    }
    return "\(model.valueText) \(model.unitLabel)\(arrow) · \(model.ageText)"
  }
}
