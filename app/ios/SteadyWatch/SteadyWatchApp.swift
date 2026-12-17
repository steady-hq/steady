import SwiftUI
import WatchConnectivity
import WidgetKit

/// The Apple Watch app: three pages (Now, Last 3 hours, Today), turned
/// with the Digital Crown or a swipe. It shows the snapshot the phone app
/// sends over WatchConnectivity (Runner/WatchGlance.swift) and keeps it
/// for the complications (SteadyWatchWidgets).
@main
struct SteadyWatchApp: App {
  @StateObject private var feed = WatchGlanceFeed.shared

  var body: some Scene {
    WindowGroup {
      WatchRoot(glance: feed.glance)
    }
    .backgroundTask(.watchConnectivity) {
      // Woken for a snapshot from the phone: the session delivers it to
      // the delegate once activated; wait for that before finishing.
      await WatchGlanceFeed.shared.activateAndWait()
    }
  }
}

struct WatchRoot: View {
  let glance: Glance?
  private let palette = SteadyPalette(.dark)

  var body: some View {
    TimelineView(.everyMinute) { context in
      let model = GlanceFrame(glance: glance, date: WatchGlanceStore.fixtureDate ?? context.date)
      NavigationStack {
        TabView {
          page(WatchCopy.nowTitle, accent: true, model) {
            WatchNowPage(model: model, palette: palette)
          }
          page(WatchCopy.recentTitle, accent: false, model) {
            WatchRecentPage(model: model, palette: palette)
          }
          page(WatchCopy.todayTitle, accent: false, model) {
            WatchTodayPage(model: model, palette: palette)
          }
        }
        .tabViewStyle(.verticalPage)
      }
    }
    .preferredColorScheme(.dark)
  }

  private func page<Content: View>(
    _ title: String, accent: Bool, _ model: GlanceFrame, @ViewBuilder content: () -> Content
  ) -> some View {
    content()
      .padding(.horizontal, 4)
      .padding(.bottom, 2)
      .navigationTitle {
        Text(title).foregroundStyle(accent ? palette.inRangeAccent : palette.labelPrimary)
      }
      .containerBackground(for: .tabView) { WatchWash(model: model, palette: palette) }
  }
}

/// Receives the phone's snapshots, keeps the latest, and hands it to the
/// pages and the complications.
@MainActor
final class WatchGlanceFeed: NSObject, ObservableObject {
  static let shared = WatchGlanceFeed()

  @Published private(set) var glance: Glance?
  private var activation: [CheckedContinuation<Void, Never>] = []

  override init() {
    super.init()
    glance = WatchGlanceStore.read()
    activate()
  }

  func activate() {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    if session.delegate == nil { session.delegate = self }
    if session.activationState != .activated { session.activate() }
  }

  func activateAndWait() async {
    activate()
    guard WCSession.isSupported(), WCSession.default.activationState != .activated else { return }
    await withCheckedContinuation { activation.append($0) }
  }

  fileprivate func receive(_ json: String) {
    guard let new = Glance.decode(Data(json.utf8)) else { return }
    // Messages can arrive out of order: keep the newest.
    if let current = glance, current.generatedAt > new.generatedAt { return }
    WatchGlanceStore.write(json)
    glance = new
    WidgetCenter.shared.reloadAllTimelines()
  }

  fileprivate func activated() {
    let waiting = activation
    activation = []
    waiting.forEach { $0.resume() }
    if let json = WCSession.default.receivedApplicationContext[WatchGlanceStore.key] as? String {
      receive(json)
    }
  }
}

extension WatchGlanceFeed: WCSessionDelegate {
  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?
  ) {
    Task { @MainActor in self.activated() }
  }

  nonisolated func session(
    _ session: WCSession, didReceiveApplicationContext context: [String: Any]
  ) {
    guard let json = context[WatchGlanceStore.key] as? String else { return }
    Task { @MainActor in self.receive(json) }
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any] = [:]) {
    guard let json = info[WatchGlanceStore.key] as? String else { return }
    Task { @MainActor in self.receive(json) }
  }
}
