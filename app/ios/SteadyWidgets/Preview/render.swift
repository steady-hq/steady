// Renders every widget size from the sample snapshots to PNGs on a Mac,
// for review without a phone (CI: .github/workflows/widgets.yml):
//
//   swiftc -parse-as-library -o /tmp/render \
//     $(grep -L -E '^import (WidgetKit|ActivityKit)' app/ios/SteadyWidgets/*.swift) \
//     app/ios/SteadyWidgets/Preview/render.swift
//   /tmp/render packages/steady_features/test/glance/fixtures out/
//
// The Lock Screen sizes are drawn white on a dark wallpaper grey, roughly
// as iOS tints them. Widget sizes are an iPhone 16 Pro's.
import AppKit
import SwiftUI

@main
struct Render {
  @MainActor
  static func main() throws {
    let args = CommandLine.arguments
    guard args.count == 3 else {
      print("usage: render <fixtures dir> <out dir>")
      exit(2)
    }
    let fixtures = URL(fileURLWithPath: args[1])
    let out = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let files = try FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }

    for file in files {
      let name = file.deletingPathExtension().lastPathComponent
      guard let glance = Glance.decode(try Data(contentsOf: file)) else {
        print("✗ \(name): does not decode")
        exit(1)
      }
      // As the widget shows it when the snapshot was made, and once the
      // reading has turned stale.
      let times = [("now", glance.generatedAt), ("later", glance.generatedAt.addingTimeInterval(40 * 60))]
      for (when, date) in times {
        let model = GlanceFrame(glance: glance, date: date)
        for scheme in [ColorScheme.light, .dark] {
          let palette = SteadyPalette(scheme)
          let tag = "\(name)-\(when)-\(scheme == .dark ? "dark" : "light")"
          try save(home(SmallGlanceView(model: model, palette: palette), model, palette, 170, 170), scheme, out, "small-\(tag)")
          try save(home(MediumGlanceView(model: model, palette: palette), model, palette, 364, 170), scheme, out, "medium-\(tag)")
        }
        let lockTag = "\(name)-\(when)"
        try save(lock(RectangularGlanceView(model: model), 172, 76), .dark, out, "lock-rect-\(lockTag)")
        try save(lock(ZStack { Circle().fill(Color.white.opacity(0.18)); CircularGlanceView(model: model) }, 76, 76), .dark, out, "lock-circle-\(lockTag)")
        try save(lock(InlineGlanceView(model: model).font(.system(size: 15, weight: .semibold)), 300, 24), .dark, out, "lock-inline-\(lockTag)")
      }
      // The live view (Live Activity): its state as the app sends it, now
      // and once stale.
      let live = LiveGlanceState(glance: glance)
      for (when, stale) in [("now", false), ("later", true)] {
        for scheme in [ColorScheme.light, .dark] {
          let palette = SteadyPalette(scheme)
          let tag = "\(name)-\(when)-\(scheme == .dark ? "dark" : "light")"
          try save(liveLock(LiveLockView(state: live, stale: stale, palette: palette), palette), scheme, out, "live-lock-\(tag)")
        }
        try save(island(LiveIslandCompact(state: live, stale: stale)), .dark, out, "live-island-compact-\(name)-\(when)")
        try save(island(LiveIslandExpanded(state: live, stale: stale)), .dark, out, "live-island-expanded-\(name)-\(when)")
        try save(watch(LiveWatchView(state: live, stale: stale)), .dark, out, "live-watch-\(name)-\(when)")
      }
      print("✓ \(name): \(glance.valueText) \(glance.unitLabel), \(glance.moments.count) moments")
    }
  }

  static func home<V: View>(_ view: V, _ model: GlanceFrame, _ palette: SteadyPalette, _ w: CGFloat, _ h: CGFloat) -> some View {
    let (color, strength) = palette.wash(model)
    return view
      .padding(16)
      .frame(width: w, height: h, alignment: .topLeading)
      .background(ZStack { palette.background; CornerWash(color: color, strength: strength) })
      .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
      .padding(12)
      .background(Color(white: 0.5))
  }

  static func lock<V: View>(_ view: V, _ w: CGFloat, _ h: CGFloat) -> some View {
    view
      .foregroundColor(.white)
      .frame(width: w, height: h, alignment: .leading)
      .padding(12)
      .background(Color(red: 0.16, green: 0.2, blue: 0.28))
  }

  /// The Lock Screen banner over a wallpaper, as wide as on an iPhone
  /// 16 Pro.
  static func liveLock<V: View>(_ view: V, _ palette: SteadyPalette) -> some View {
    view
      .frame(width: 370, alignment: .leading)
      .background(palette.background.opacity(0.72))
      .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      .padding(16)
      .background(LinearGradient(
        colors: [Color(red: 0.2, green: 0.3, blue: 0.45), Color(red: 0.55, green: 0.42, blue: 0.5)],
        startPoint: .top, endPoint: .bottom))
  }

  /// The Smart Stack tile on a 49 mm Apple Watch Ultra, about 180×84 pt
  /// inside the system's own padding.
  static func watch<V: View>(_ view: V) -> some View {
    view
      .frame(width: 180, height: 84)
      .padding(12)
      .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(white: 0.11)))
      .padding(12)
      .background(Color.black)
  }

  static func island<V: View>(_ view: V) -> some View {
    view
      .padding(12)
      .background(Color(white: 0.92))
  }

  @MainActor
  static func save<V: View>(_ view: V, _ scheme: ColorScheme, _ dir: URL, _ name: String) throws {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
    renderer.scale = 2
    guard let image = renderer.nsImage,
      let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { throw NSError(domain: "render", code: 1) }
    try png.write(to: dir.appendingPathComponent("\(name).png"))
  }
}

/// The Dynamic Island, compact: the value left of the camera, the trend
/// right of it.
struct LiveIslandCompact: View {
  let state: LiveGlanceState
  let stale: Bool

  var body: some View {
    HStack(spacing: 0) {
      LiveCompactValue(state: state, stale: stale)
        .frame(width: 52, alignment: .leading)
      Capsule().fill(Color(white: 0.08)).frame(width: 126, height: 37)
      LiveCompactTrend(state: state, stale: stale)
        .frame(width: 40, alignment: .trailing)
    }
    .padding(.horizontal, 14)
    .frame(height: 37)
    .background(Capsule().fill(Color.black))
  }
}

/// The Dynamic Island, expanded.
struct LiveIslandExpanded: View {
  let state: LiveGlanceState
  let stale: Bool

  var body: some View {
    VStack(spacing: 8) {
      Capsule().fill(Color(white: 0.08)).frame(width: 126, height: 37)
      LiveExpandedTop(state: state, stale: stale)
      LiveExpandedCurve(state: state, stale: stale)
    }
    .padding(.horizontal, 20)
    .padding(.top, 10)
    .padding(.bottom, 18)
    .frame(width: 370)
    .background(RoundedRectangle(cornerRadius: 44, style: .continuous).fill(Color.black))
  }
}
