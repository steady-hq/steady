import Foundation

/// The snapshot the app writes for the widgets: the JSON form of
/// `GlanceSnapshot` in `steady_core` (`glance_snapshot.dart`). Every word
/// and number is made in Dart; this side only reads and lays it out.
struct Glance: Decodable, Equatable {
  struct Point: Equatable {
    let time: Date
    let mgdl: Double
  }

  struct Moment: Decodable, Equatable {
    let at: Date
    let ageText: String
    let isStale: Bool

    private enum CodingKeys: String, CodingKey { case at, ageText, isStale }

    init(at: Date, ageText: String, isStale: Bool) {
      self.at = at
      self.ageText = ageText
      self.isStale = isStale
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      at = Glance.date(try c.decode(Double.self, forKey: .at))
      ageText = try c.decode(String.self, forKey: .ageText)
      isStale = try c.decode(Bool.self, forKey: .isStale)
    }
  }

  enum Trend: String {
    case risingFast, rising, flat, falling, fallingFast

    /// Degrees clockwise from pointing right, like the app's arrow.
    var angle: Double {
      switch self {
      case .risingFast: return -90
      case .rising: return -45
      case .flat: return 0
      case .falling: return 45
      case .fallingFast: return 90
      }
    }
  }

  enum Band: String {
    case veryLow, low, inRange, high, veryHigh
  }

  /// Today so far (`GlanceToday`): shares of the time with readings, and
  /// the figures as text.
  struct Today: Decodable, Equatable {
    let below: Double
    let inRange: Double
    let above: Double
    let inRangeText: String
    let averageText: String
    let aboveText: String
    let belowText: String
    let coveredText: String

    private enum CodingKeys: String, CodingKey {
      case below, inRange, above, inRangeText, averageText, aboveText, belowText, coveredText
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      below = try c.decode(Double.self, forKey: .below)
      inRange = try c.decode(Double.self, forKey: .inRange)
      above = try c.decode(Double.self, forKey: .above)
      inRangeText = try c.decode(String.self, forKey: .inRangeText)
      averageText = try c.decode(String.self, forKey: .averageText)
      aboveText = try c.decode(String.self, forKey: .aboveText)
      belowText = try c.decodeIfPresent(String.self, forKey: .belowText) ?? ""
      coveredText = try c.decode(String.self, forKey: .coveredText)
    }
  }

  /// The schema this code reads (`GlanceSnapshot.schemaVersion`).
  static let schemaVersion = 1

  let version: Int
  let generatedAt: Date
  let readingTime: Date?
  /// The latest value in mg/dL, for drawing only (the watch gauge).
  let mgdl: Double?
  let valueText: String
  let unitLabel: String
  let trend: Trend?
  let trendLabel: String
  let band: Band?
  let bandLabel: String
  let isStale: Bool
  let targetLow: Double
  let targetHigh: Double
  let last3Hours: [Point]
  let last12Hours: [Point]
  let chartLow: Double
  let chartHigh: Double
  let moments: [Moment]
  /// "In your range of 70–180"; shown while the reading is fresh.
  let rangeText: String
  /// The target limits in the person's unit, for chart labels.
  let targetLowText: String
  let targetHighText: String
  /// "Rose 38 after 08:30", and "now levelling out" to follow it while
  /// the reading is fresh.
  let recentText: String
  let recentTrendText: String
  let today: Today?

  private enum CodingKeys: String, CodingKey {
    case v, generatedAt, readingTime, mgdl, valueText, unitLabel, trend, trendLabel
    case band, bandLabel, isStale, targetLow, targetHigh, last3Hours
    case last12Hours, chartLow, chartHigh, moments
    case rangeText, targetLowText, targetHighText, recentText, recentTrendText, today
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .v)
    generatedAt = Glance.date(try c.decode(Double.self, forKey: .generatedAt))
    readingTime = try c.decodeIfPresent(Double.self, forKey: .readingTime).map(Glance.date)
    mgdl = try c.decodeIfPresent(Double.self, forKey: .mgdl)
    valueText = try c.decode(String.self, forKey: .valueText)
    unitLabel = try c.decode(String.self, forKey: .unitLabel)
    trend = try c.decodeIfPresent(String.self, forKey: .trend).flatMap(Trend.init(rawValue:))
    trendLabel = try c.decodeIfPresent(String.self, forKey: .trendLabel) ?? ""
    band = try c.decodeIfPresent(String.self, forKey: .band).flatMap(Band.init(rawValue:))
    bandLabel = try c.decodeIfPresent(String.self, forKey: .bandLabel) ?? ""
    isStale = try c.decode(Bool.self, forKey: .isStale)
    targetLow = try c.decode(Double.self, forKey: .targetLow)
    targetHigh = try c.decode(Double.self, forKey: .targetHigh)
    last3Hours = try Glance.curve(c.decodeIfPresent([[Double]].self, forKey: .last3Hours))
    last12Hours = try Glance.curve(c.decodeIfPresent([[Double]].self, forKey: .last12Hours))
    chartLow = try c.decodeIfPresent(Double.self, forKey: .chartLow) ?? targetLow
    chartHigh = try c.decodeIfPresent(Double.self, forKey: .chartHigh) ?? targetHigh
    moments = try c.decodeIfPresent([Moment].self, forKey: .moments) ?? []
    rangeText = try c.decodeIfPresent(String.self, forKey: .rangeText) ?? ""
    targetLowText = try c.decodeIfPresent(String.self, forKey: .targetLowText) ?? ""
    targetHighText = try c.decodeIfPresent(String.self, forKey: .targetHighText) ?? ""
    recentText = try c.decodeIfPresent(String.self, forKey: .recentText) ?? ""
    recentTrendText = try c.decodeIfPresent(String.self, forKey: .recentTrendText) ?? ""
    today = try c.decodeIfPresent(Today.self, forKey: .today)
  }

  static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

  private static func curve(_ pairs: [[Double]]?) -> [Point] {
    (pairs ?? []).compactMap { p in
      p.count == 2 ? Point(time: date(p[0]), mgdl: p[1]) : nil
    }
  }

  static func decode(_ data: Data) -> Glance? {
    guard let glance = try? JSONDecoder().decode(Glance.self, from: data),
      glance.version <= schemaVersion
    else { return nil }
    return glance
  }

  /// Today's figures, while [date] is still the local day of the latest
  /// reading; nil after midnight until the phone sends a new snapshot.
  func today(at date: Date, calendar: Calendar = .current) -> Today? {
    guard let today, let readingTime,
      calendar.isDate(readingTime, inSameDayAs: date)
    else { return nil }
    return today
  }

  /// The moment that holds at [date]: the last one that has started.
  func moment(at date: Date) -> Moment? {
    moments.last { $0.at <= date } ?? moments.first
  }
}

/// Reads the snapshot the app keeps for the widgets.
enum GlanceStore {
  /// The widget kind, for reloads from the app.
  static let widgetKind = "SteadyGlucose"

  static func read() -> Glance? {
    guard let json = SharedGlanceStore.read() else { return nil }
    return Glance.decode(Data(json.utf8))
  }
}
