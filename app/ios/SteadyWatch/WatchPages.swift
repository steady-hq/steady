import SwiftUI

// The watch app's three pages, in plain SwiftUI so they also render on a
// Mac for previews (SteadyWidgets/Preview/render.swift). Every word and
// number comes from the snapshot the phone sends (GlanceModel.swift);
// these views only lay it out. Colours are the steady_ui dark tokens
// (SteadyPalette in GlanceViews.swift): the watch is always dark.

/// What the pages show when the phone has sent nothing yet.
enum WatchCopy {
  static let appName = "Steady"
  static let nowTitle = "Steady"
  static let recentTitle = "Last 3 hours"
  static let todayTitle = "Today"
  static let noSnapshot = "Open Steady on your iPhone to see your readings here."
  static let noReadings = "No readings yet"
  static let noToday = "No readings yet today."
  static let inRange = "in range"
  static let average = "Average"
  static let above = "Above range"
  static let below = "Below range"
  static let readings = "Readings"
}

/// Page 1, Now: the value, the trend in words, where the person's range
/// is, and how old the reading is.
struct WatchNowPage: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .lastTextBaseline, spacing: 5) {
        Text(model.valueText)
          .font(.system(size: 60, weight: .light))
          .monospacedDigit()
          .tracking(-1.5)
          .foregroundColor(palette.value(model))
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        if model.hasValue {
          Text(model.unitLabel)
            .font(.system(size: 13))
            .foregroundColor(palette.labelTertiary)
            .lineLimit(1)
            .fixedSize()
        }
      }
      if let trend = model.trend, let g = model.glance {
        HStack(spacing: 6) {
          TrendArrow(trend: trend, size: 17, weight: .semibold)
          Text(g.trendLabel)
            .font(.system(size: 19, weight: .medium))
            .lineLimit(1)
        }
        .foregroundColor(palette.labelPrimary)
        .padding(.top, 2)
      }
      Spacer(minLength: 8)
      Rectangle()
        .fill(Color.white.opacity(0.14))
        .frame(height: 0.5)
        .padding(.bottom, 6)
      if let g = model.glance, !model.isStale, !g.rangeText.isEmpty {
        Text(g.rangeText)
          .font(.system(size: 15))
          .foregroundColor(palette.labelSecondary)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(model.glance == nil ? WatchCopy.noSnapshot : model.ageText)
        .font(.system(size: 13))
        .foregroundColor(palette.labelTertiary)
        .lineLimit(3)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(spoken)
  }

  /// "Glucose 142 mg/dL, Rising, In your range of 70–180, 2 min ago".
  private var spoken: String {
    guard let g = model.glance else { return WatchCopy.noSnapshot }
    guard model.hasValue else { return "Glucose, \(model.ageText)" }
    var parts = ["Glucose \(g.valueText) \(g.unitLabel)"]
    if !model.isStale {
      if model.trend != nil { parts.append(g.trendLabel) }
      if !g.rangeText.isEmpty { parts.append(g.rangeText) }
    }
    parts.append(model.ageText)
    return parts.joined(separator: ", ")
  }
}

/// Page 2, Last 3 hours: the curve against the range band, hour labels,
/// and one sentence on what happened.
struct WatchRecentPage: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  private static let span: TimeInterval = 3 * 3600
  /// Room for "10.0" right of the curve.
  private static let labelWidth: CGFloat = 26

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let g = model.glance, model.hasValue {
        chart(g)
          .frame(maxWidth: .infinity)
          .frame(minHeight: 90, maxHeight: .infinity)
        if !g.recentText.isEmpty {
          Text(sentence(g))
            .font(.system(size: 14))
            .foregroundColor(palette.labelSecondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("Last 3 hours: \(sentence(g))")
        }
      } else {
        Spacer()
        Text(model.glance == nil ? WatchCopy.noSnapshot : WatchCopy.noReadings)
          .font(.system(size: 15))
          .foregroundColor(palette.labelSecondary)
        Spacer()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  /// "Rose 38 after 08:30, now levelling out", the second part only while
  /// the reading is fresh.
  private func sentence(_ g: Glance) -> String {
    guard !model.isStale, !g.recentTrendText.isEmpty else { return g.recentText }
    return "\(g.recentText), \(g.recentTrendText)"
  }

  private func chart(_ g: Glance) -> some View {
    VStack(spacing: 3) {
      HStack(alignment: .top, spacing: 4) {
        GlanceCurve(
          points: g.last3Hours,
          end: model.date,
          span: Self.span,
          low: g.chartLow,
          high: g.chartHigh,
          targetLow: g.targetLow,
          targetHigh: g.targetHigh,
          line: model.isStale ? palette.labelTertiary : palette.labelPrimary,
          dot: palette.value(model),
          bandFill: Color.white.opacity(0.05),
          bandEdge: palette.rangeBandEdge,
          lineWidth: 2
        )
        limitLabels(g)
      }
      hourLabels
    }
  }

  /// The range limits at the band's edges, on the right.
  private func limitLabels(_ g: Glance) -> some View {
    GeometryReader { geo in
      let range = max(g.chartHigh - g.chartLow, 1)
      let y = { (v: Double) in CGFloat((g.chartHigh - v) / range) * geo.size.height }
      ZStack(alignment: .topTrailing) {
        Text(g.targetHighText).position(x: geo.size.width / 2, y: y(g.targetHigh))
        Text(g.targetLowText).position(x: geo.size.width / 2, y: y(g.targetLow))
      }
      .font(.system(size: 10))
      .monospacedDigit()
      .lineLimit(1)
      .fixedSize()
      .foregroundColor(palette.labelTertiary)
    }
    .frame(width: Self.labelWidth)
    .accessibilityHidden(true)
  }

  /// The two whole hours inside the window, under the curve.
  private var hourLabels: some View {
    GeometryReader { geo in
      let start = model.date.addingTimeInterval(-Self.span)
      let w = geo.size.width - Self.labelWidth - 4
      ForEach(Self.wholeHours(from: start, to: model.date), id: \.self) { hour in
        Text(Self.hourText(hour))
          .font(.system(size: 10))
          .monospacedDigit()
          .foregroundColor(palette.labelTertiary)
          .position(x: CGFloat(hour.timeIntervalSince(start) / Self.span) * w, y: 6)
      }
    }
    .frame(height: 12)
    .accessibilityHidden(true)
  }

  /// Whole hours after [start] that leave room for a label at both ends.
  static func wholeHours(from start: Date, to end: Date, calendar: Calendar = .current) -> [Date] {
    var out: [Date] = []
    guard
      var hour = calendar.nextDate(
        after: start, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime)
    else { return out }
    while hour < end {
      let fromStart = hour.timeIntervalSince(start), toEnd = end.timeIntervalSince(hour)
      if fromStart > 15 * 60 && toEnd > 20 * 60 { out.append(hour) }
      hour = hour.addingTimeInterval(3600)
    }
    return out
  }

  /// "13:00", in the 24-hour form the phone's words use ("after 13:36").
  static func hourText(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .current
    f.dateFormat = "HH:mm"
    return f.string(from: date)
  }
}

/// Page 3, Today: the share in range as a number and a bar, then the
/// average, time above the range, and how much of the day has readings
/// (or time below the range, when there was any).
struct WatchTodayPage: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let today = model.glance?.today(at: model.date) {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
          Text(today.inRangeText)
            .font(.system(size: 42, weight: .light))
            .monospacedDigit()
            .tracking(-1)
            .lineLimit(1)
          Text(WatchCopy.inRange)
            .font(.system(size: 15))
            .foregroundColor(palette.labelSecondary)
            .lineLimit(1)
        }
        .foregroundColor(palette.labelPrimary)
        .accessibilityElement(children: .combine)
        RangeBar(today: today, palette: palette)
          .frame(height: 6)
          .padding(.top, 4)
          .padding(.bottom, 6)
        row(WatchCopy.average, "\(today.averageText) \(model.unitLabel)", spoken: "\(today.averageText) \(model.unitLabel)")
        divider
        row(WatchCopy.above, today.aboveText, spoken: today.aboveText)
        divider
        // Time below the range takes the last row when there was any.
        if today.below > 0, !today.belowText.isEmpty {
          row(WatchCopy.below, today.belowText, spoken: today.belowText)
        } else {
          row(WatchCopy.readings, today.coveredText, spoken: today.coveredText)
        }
      } else {
        Spacer()
        Text(model.glance == nil ? WatchCopy.noSnapshot : WatchCopy.noToday)
          .font(.system(size: 15))
          .foregroundColor(palette.labelSecondary)
        Spacer()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var divider: some View {
    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.5)
  }

  private func row(_ label: String, _ value: String, spoken: String) -> some View {
    HStack {
      Text(label).foregroundColor(palette.labelSecondary)
      Spacer(minLength: 6)
      Text(value).foregroundColor(palette.labelPrimary).monospacedDigit()
    }
    .font(.system(size: 15))
    .lineLimit(1)
    .minimumScaleFactor(0.8)
    .padding(.vertical, 6)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(spoken)")
  }
}

/// Today's time below, in and above the range, as one thin bar.
struct RangeBar: View {
  let today: Glance.Today
  let palette: SteadyPalette

  var body: some View {
    GeometryReader { geo in
      HStack(spacing: 0) {
        palette.forBand(.low).frame(width: geo.size.width * today.below)
        palette.inRangeAccent.frame(width: geo.size.width * today.inRange)
        palette.forBand(.high).frame(width: geo.size.width * today.above)
      }
      .frame(width: geo.size.width, alignment: .leading)
      .background(Color(white: 0.46, opacity: 0.3))
      .clipShape(Capsule())
    }
    .accessibilityHidden(true)
  }
}

/// The page ground: black with the corner wash of the reading's colour.
struct WatchWash: View {
  let model: GlanceFrame
  let palette: SteadyPalette

  var body: some View {
    let (color, strength) = palette.wash(model)
    ZStack {
      Color.black
      CornerWash(color: color, strength: strength)
    }
  }
}
