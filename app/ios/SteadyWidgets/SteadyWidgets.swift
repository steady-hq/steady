import SwiftUI
import WidgetKit

/// The Home Screen and Lock Screen widgets. They read the snapshot the app
/// keeps in the App Group and show one entry per moment, so the age moves
/// on ("5 min ago", then "Last updated 20 min ago") without the app running.
/// The app reloads them when a new snapshot is written.
@main
struct SteadyWidgets: WidgetBundle {
  var body: some Widget {
    GlucoseWidget()
    if #available(iOSApplicationExtension 16.2, *) {
      LiveGlanceWidget()
    }
  }
}

struct GlanceEntry: TimelineEntry {
  let date: Date
  let glance: Glance?

  var model: GlanceFrame { GlanceFrame(glance: glance, date: date) }
}

struct GlanceProvider: TimelineProvider {
  func placeholder(in context: Context) -> GlanceEntry {
    GlanceEntry(date: Date(), glance: nil)
  }

  func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
    completion(GlanceEntry(date: Date(), glance: GlanceStore.read()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
    let now = Date()
    guard let glance = GlanceStore.read() else {
      completion(Timeline(entries: [GlanceEntry(date: now, glance: nil)], policy: .never))
      return
    }
    // One entry for the moment that holds now, then one per later moment.
    var entries = [GlanceEntry(date: now, glance: glance)]
    for m in glance.moments where m.at > now {
      entries.append(GlanceEntry(date: m.at, glance: glance))
    }
    // The app reloads the widgets when it has something new; until then
    // the last moment holds.
    completion(Timeline(entries: entries, policy: .never))
  }
}

struct GlucoseWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: GlanceStore.widgetKind, provider: GlanceProvider()) { entry in
      GlanceWidgetView(entry: entry)
    }
    .configurationDisplayName("Glucose")
    .description("Your latest reading from Steady and the last few hours.")
    .supportedFamilies([
      .systemSmall, .systemMedium,
      .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ])
    .contentMarginsDisabledIfAvailable()
  }
}

struct GlanceWidgetView: View {
  let entry: GlanceEntry
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let model = entry.model
    let palette = SteadyPalette(scheme)
    switch family {
    case .systemMedium:
      MediumGlanceView(model: model, palette: palette)
        .padding(16)
        .homeBackground(model: model, palette: palette)
    case .accessoryRectangular:
      RectangularGlanceView(model: model)
        .lockBackground(nil)
    case .accessoryCircular:
      CircularGlanceView(model: model)
        .lockBackground(AnyView(AccessoryWidgetBackground()))
    case .accessoryInline:
      InlineGlanceView(model: model)
        .lockBackground(nil)
    default:
      SmallGlanceView(model: model, palette: palette)
        .padding(16)
        .homeBackground(model: model, palette: palette)
    }
  }
}

extension WidgetConfiguration {
  /// The views pad themselves, the same on iOS 16 and 17.
  func contentMarginsDisabledIfAvailable() -> some WidgetConfiguration {
    if #available(iOSApplicationExtension 17.0, *) {
      return self.contentMarginsDisabled()
    }
    return self
  }
}

extension View {
  /// The page ground with the corner wash, as the widget's container
  /// background on iOS 17 (so the system can remove it in tinted modes).
  @ViewBuilder
  func homeBackground(model: GlanceFrame, palette: SteadyPalette) -> some View {
    let (color, strength) = palette.wash(model)
    let ground = ZStack {
      palette.background
      CornerWash(color: color, strength: strength)
    }
    if #available(iOSApplicationExtension 17.0, *) {
      self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { ground }
    } else {
      self.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ground)
    }
  }

  @ViewBuilder
  func lockBackground(_ background: AnyView?) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) { background ?? AnyView(Color.clear) }
    } else if let background {
      ZStack {
        background
        self
      }
    } else {
      self
    }
  }
}
