import SwiftUI

// The watch complications, in plain SwiftUI so they also render on a Mac
// for previews (SteadyWidgets/Preview/render.swift). WidgetKit wraps them
// in SteadyWatchWidgets.swift.

/// Circular: a gauge. The value in the middle, a dot where it sits on the
/// scale, and the person's range as a green arc on a grey track.
struct WatchGaugeComplication: View {
  let model: GlanceFrame
  /// Green in full colour; the system tints it in tinted faces.
  var rangeColor: Color = Color(hex: 0x3DD6A3)

  /// The gauge's scale, in mg/dL. Wide enough for nearly every reading;
  /// values outside it sit at its ends.
  static let scaleLow = 40.0
  static let scaleHigh = 300.0
  /// The track opens at the bottom: from 135° to 405°, clockwise from 3
  /// o'clock.
  static let startAngle = 135.0
  static let sweep = 270.0

  /// Where [mgdl] sits along the track, 0 to 1.
  static func position(_ mgdl: Double) -> Double {
    (min(max(mgdl, scaleLow), scaleHigh) - scaleLow) / (scaleHigh - scaleLow)
  }

  var body: some View {
    GeometryReader { geo in
      let side = min(geo.size.width, geo.size.height)
      let line = side * 0.075
      let radius = side / 2 - line / 2 - 1
      let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
      ZStack {
        arc(center, radius, 0, 1)
          .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: line, lineCap: .round))
        if let g = model.glance {
          arc(center, radius, Self.position(g.targetLow), Self.position(g.targetHigh))
            .stroke(
              model.isStale ? Color.white.opacity(0.5) : rangeColor,
              style: StrokeStyle(lineWidth: line, lineCap: .round))
        }
        if let mgdl = model.glance?.mgdl, model.hasValue {
          let angle = (Self.startAngle + Self.sweep * Self.position(mgdl)) * .pi / 180
          Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.black, lineWidth: line * 0.45))
            .frame(width: line * 2, height: line * 2)
            .position(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            .opacity(model.isStale ? 0.5 : 1)
        }
        Text(model.valueText)
          .font(.system(size: side * 0.32, weight: .medium))
          .monospacedDigit()
          .minimumScaleFactor(0.5)
          .lineLimit(1)
          .frame(width: side * 0.66)
          .opacity(model.isStale ? 0.55 : 1)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }

  private func arc(_ center: CGPoint, _ radius: CGFloat, _ from: Double, _ to: Double) -> Path {
    Path { p in
      p.addArc(
        center: center, radius: radius,
        startAngle: .degrees(Self.startAngle + Self.sweep * from),
        endAngle: .degrees(Self.startAngle + Self.sweep * to),
        clockwise: false)
    }
  }
}

/// Rectangular: the name, the value with the trend, and "In range · 92%
/// today".
struct WatchRectangularComplication: View {
  let model: GlanceFrame
  var accent: Color = Color(hex: 0x3DD6A3)

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text("STEADY")
        .font(.system(size: 12, weight: .semibold))
        .foregroundColor(accent)
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(model.valueText)
          .font(.system(size: 26, weight: .medium))
          .monospacedDigit()
          .lineLimit(1)
        if let trend = model.trend, let g = model.glance {
          TrendArrow(trend: trend, size: 15, weight: .semibold)
          Text(g.trendLabel)
            .font(.system(size: 15))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else if model.hasValue {
          Text(model.unitLabel)
            .font(.system(size: 13))
            .opacity(0.7)
        }
      }
      .opacity(model.isStale ? 0.6 : 1)
      Text(detail)
        .font(.system(size: 13))
        .opacity(0.75)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(model.spoken)
  }

  /// "In range · 92% today" while fresh; the age once stale.
  private var detail: String {
    guard let g = model.glance, model.hasValue, !model.isStale else { return model.ageText }
    guard let today = g.today(at: model.date) else { return g.bandLabel }
    return "\(g.bandLabel) · \(today.inRangeText) today"
  }
}

/// Inline, over the time: "142 ↗ Rising".
struct WatchInlineComplication: View {
  let model: GlanceFrame

  var body: some View {
    Text(text).accessibilityLabel(model.spoken)
  }

  private var text: String {
    guard let g = model.glance, model.hasValue else { return model.ageText }
    guard let trend = model.trend else { return "\(g.valueText) \(g.unitLabel)" }
    let arrow: String
    switch trend {
    case .risingFast: arrow = "↑"
    case .rising: arrow = "↗"
    case .flat: arrow = "→"
    case .falling: arrow = "↘"
    case .fallingFast: arrow = "↓"
    }
    return "\(g.valueText) \(arrow) \(g.trendLabel)"
  }
}
