import SwiftUI
import WidgetKit

/// The watch complications. They read the snapshot the watch app keeps in
/// the shared keychain group (WatchGlanceStore.swift) and show one entry
/// per moment, so the age moves on without the phone. The watch app
/// reloads them when the phone sends a new snapshot.
@main
struct SteadyWatchWidgets: WidgetBundle {
  var body: some Widget {
    WatchGlucoseComplication()
  }
}

struct WatchGlanceEntry: TimelineEntry {
  let date: Date
  let glance: Glance?

  var model: GlanceFrame { GlanceFrame(glance: glance, date: date) }
}

struct WatchGlanceProvider: TimelineProvider {
  func placeholder(in context: Context) -> WatchGlanceEntry {
    WatchGlanceEntry(date: Date(), glance: nil)
  }

  func getSnapshot(in context: Context, completion: @escaping (WatchGlanceEntry) -> Void) {
    completion(WatchGlanceEntry(date: Date(), glance: GlanceStore.read()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<WatchGlanceEntry>) -> Void) {
    let now = Date()
    guard let glance = GlanceStore.read() else {
      completion(Timeline(entries: [WatchGlanceEntry(date: now, glance: nil)], policy: .never))
      return
    }
    var entries = [WatchGlanceEntry(date: now, glance: glance)]
    for m in glance.moments where m.at > now {
      entries.append(WatchGlanceEntry(date: m.at, glance: glance))
    }
    // Today's figures end at midnight.
    if let midnight = Calendar.current.nextDate(
      after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime),
      glance.today != nil
    {
      entries.append(WatchGlanceEntry(date: midnight, glance: glance))
      entries.sort { $0.date < $1.date }
    }
    completion(Timeline(entries: entries, policy: .never))
  }
}

struct WatchGlucoseComplication: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: GlanceStore.widgetKind, provider: WatchGlanceProvider()) { entry in
      WatchComplicationView(entry: entry)
    }
    .configurationDisplayName("Glucose")
    .description("Your latest reading from Steady.")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
  }
}

struct WatchComplicationView: View {
  let entry: WatchGlanceEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    let model = entry.model
    Group {
      switch family {
      case .accessoryRectangular:
        WatchRectangularComplication(model: model)
      case .accessoryInline:
        WatchInlineComplication(model: model)
      case .accessoryCorner:
        Text(model.valueText)
          .font(.system(size: 20, weight: .medium))
          .monospacedDigit()
          .widgetLabel { WatchInlineComplication(model: model) }
      default:
        WatchGaugeComplication(model: model)
          .widgetAccentable()
      }
    }
    .containerBackground(for: .widget) { Color.clear }
  }
}
