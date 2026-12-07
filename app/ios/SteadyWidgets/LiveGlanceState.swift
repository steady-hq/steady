import Foundation

/// What the live glucose view on the Lock Screen and in the Dynamic Island
/// shows: the latest reading from the widgets' snapshot ([Glance]), cut
/// down to what fits in a Live Activity (4 KB at most). Every word and
/// number still comes from Dart; this only picks fields.
struct LiveGlanceState: Codable, Hashable {
  /// The latest value, e.g. "121" or "6.7", or "--" without a reading.
  var valueText: String
  var unitLabel: String
  /// `Glance.Trend` raw value; nil when stale or unknown.
  var trend: String?
  var trendLabel: String
  /// `Glance.Band` raw value; nil without a reading.
  var band: String?
  var bandLabel: String
  var readingTime: Date?
  /// When the reading turns stale; the system then shows the view as
  /// stale (`context.isStale`) without the app running.
  var staleAt: Date?
  /// The words once stale, e.g. "Last updated at 14:05".
  var staleText: String
  /// The last three hours as `[seconds before readingTime, mg/dL]`.
  var curve: [[Int]]
  var chartLow: Double
  var chartHigh: Double
  var targetLow: Double
  var targetHigh: Double

  init(glance g: Glance) {
    valueText = g.valueText
    unitLabel = g.unitLabel
    trend = g.isStale ? nil : g.trend?.rawValue
    trendLabel = g.trendLabel
    band = g.band?.rawValue
    bandLabel = g.bandLabel
    readingTime = g.readingTime
    staleAt = g.readingTime == nil ? nil : g.moments.first(where: { $0.isStale })?.at
    staleText = g.moments.last?.ageText ?? ""
    let anchor = g.readingTime ?? g.generatedAt
    curve = g.last3Hours.map { [Int(anchor.timeIntervalSince($0.time).rounded()), Int($0.mgdl.rounded())] }
    chartLow = g.chartLow
    chartHigh = g.chartHigh
    targetLow = g.targetLow
    targetHigh = g.targetHigh
  }

  var trendValue: Glance.Trend? { trend.flatMap(Glance.Trend.init(rawValue:)) }
  var bandValue: Glance.Band? { band.flatMap(Glance.Band.init(rawValue:)) }
  var hasReading: Bool { readingTime != nil }

  var points: [Glance.Point] {
    let anchor = readingTime ?? Date()
    return curve.compactMap { p in
      p.count == 2
        ? Glance.Point(time: anchor.addingTimeInterval(-Double(p[0])), mgdl: Double(p[1])) : nil
    }
  }

  /// Stale by [date], as the system would show it.
  func isStale(at date: Date) -> Bool {
    guard let staleAt else { return true }
    return date >= staleAt
  }
}
