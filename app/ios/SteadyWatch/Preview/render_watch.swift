// Renders the watch app's pages and complications from the sample
// snapshots to PNGs on a Mac, for review without a watch (CI:
// .github/workflows/widgets.yml):
//
//   swiftc -parse-as-library -o /tmp/render-watch \
//     app/ios/SteadyWidgets/GlanceModel.swift app/ios/SteadyWidgets/GlanceViews.swift \
//     app/ios/SteadyWidgets/SharedGlanceStore.swift app/ios/SteadyWatch/WatchPages.swift \
//     app/ios/SteadyWatchWidgets/WatchComplicationViews.swift \
//     app/ios/SteadyWatch/Preview/render_watch.swift
//   TZ=UTC /tmp/render-watch packages/steady_features/test/glance/fixtures out/
//
// Pages are drawn at the 46 mm screen (208×248 pt) and the 41 mm one
// (176×215 pt), with a title row standing in for watchOS's own.
// The fixtures were made in UTC, so render in UTC for matching clock times.
import AppKit
import SwiftUI

@main
struct RenderWatch {
  static let sizes: [(String, CGFloat, CGFloat)] = [("46mm", 208, 248), ("41mm", 176, 215)]

  @MainActor
  static func main() throws {
    let args = CommandLine.arguments
    guard args.count == 3 else {
      print("usage: render-watch <fixtures dir> <out dir>")
      exit(2)
    }
    let fixtures = URL(fileURLWithPath: args[1])
    let out = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let files = try FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    let palette = SteadyPalette(.dark)

    for file in files {
      let name = file.deletingPathExtension().lastPathComponent
      guard let glance = Glance.decode(try Data(contentsOf: file)) else {
        print("✗ \(name): does not decode")
        exit(1)
      }
      let times = [("now", glance.generatedAt), ("later", glance.generatedAt.addingTimeInterval(40 * 60))]
      for (when, date) in times {
        let model = GlanceFrame(glance: glance, date: date)
        for (size, w, h) in sizes {
          let tag = "\(name)-\(when)-\(size)"
          try save(page(WatchCopy.nowTitle, accent: true, model, palette, w, h) {
            WatchNowPage(model: model, palette: palette)
          }, out, "watch-now-\(tag)")
          try save(page(WatchCopy.recentTitle, accent: false, model, palette, w, h) {
            WatchRecentPage(model: model, palette: palette)
          }, out, "watch-recent-\(tag)")
          try save(page(WatchCopy.todayTitle, accent: false, model, palette, w, h) {
            WatchTodayPage(model: model, palette: palette)
          }, out, "watch-today-\(tag)")
        }
        try save(face(model), out, "watch-face-\(name)-\(when)")
      }
      print("✓ \(name)")
    }
    let none = GlanceFrame(glance: nil, date: Date())
    try save(page(WatchCopy.nowTitle, accent: true, none, palette, 208, 248) {
      WatchNowPage(model: none, palette: palette)
    }, out, "watch-now-nothing-46mm")
  }

  static func page<V: View>(
    _ title: String, accent: Bool, _ model: GlanceFrame, _ palette: SteadyPalette,
    _ w: CGFloat, _ h: CGFloat, @ViewBuilder _ content: () -> V
  ) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(title).foregroundColor(accent ? palette.inRangeAccent : palette.labelPrimary)
        Spacer()
        Text("10:09").foregroundColor(palette.labelPrimary)
      }
      .font(.system(size: 15, weight: .semibold))
      .padding(.horizontal, 10)
      .padding(.top, 10)
      content()
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
    .frame(width: w, height: h)
    .background(WatchWash(model: model, palette: palette))
    .clipShape(RoundedRectangle(cornerRadius: w * 0.2, style: .continuous))
    .padding(10)
    .background(Color(white: 0.1))
  }

  /// A modular face with the three complications, tinted white as in
  /// full colour.
  static func face(_ model: GlanceFrame) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        WatchInlineComplication(model: model).font(.system(size: 14, weight: .semibold))
        Spacer()
        Text("10:09").font(.system(size: 26, weight: .medium))
      }
      WatchRectangularComplication(model: model)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.08)))
      HStack(spacing: 10) {
        WatchGaugeComplication(model: model)
          .padding(5)
          .frame(width: 54, height: 54)
          .background(Circle().fill(Color(white: 0.08)))
        Spacer()
      }
    }
    .foregroundColor(.white)
    .padding(14)
    .frame(width: 208, height: 248, alignment: .top)
    .background(Color.black)
    .clipShape(RoundedRectangle(cornerRadius: 42, style: .continuous))
    .padding(10)
    .background(Color(white: 0.1))
  }

  @MainActor
  static func save<V: View>(_ view: V, _ dir: URL, _ name: String) throws {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
    renderer.scale = 2
    guard let image = renderer.nsImage,
      let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else { throw NSError(domain: "render", code: 1) }
    try png.write(to: dir.appendingPathComponent("\(name).png"))
  }
}
