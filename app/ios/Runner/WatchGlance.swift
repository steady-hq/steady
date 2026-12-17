import Foundation
import WatchConnectivity

/// Sends the widgets' snapshot to the Apple Watch app (SteadyWatch) each
/// time the app publishes one, in the foreground or on a background wake.
///
/// The latest snapshot goes as the application context, which the watch
/// gets the next time it can, replacing any older one. While a Steady
/// complication is on the watch face it also goes as a complication
/// transfer, which wakes the watch app to update it (iOS allows a limited
/// number a day; after that the application context still arrives).
final class WatchGlance: NSObject, WCSessionDelegate {
  static let shared = WatchGlance()

  /// The key the watch reads the snapshot's JSON from (WatchGlanceStore).
  static let key = "glance"

  private let queue = DispatchQueue(label: "steady.watch-glance")
  private var pending: String?

  func start() {
    guard WCSession.isSupported() else { return }
    let session = WCSession.default
    session.delegate = self
    session.activate()
  }

  func send(_ json: String) {
    guard WCSession.isSupported() else { return }
    queue.async {
      let session = WCSession.default
      guard session.activationState == .activated else {
        self.pending = json
        if session.delegate == nil { self.start() }
        return
      }
      self.deliver(json, session)
    }
  }

  private func deliver(_ json: String, _ session: WCSession) {
    guard session.isPaired, session.isWatchAppInstalled else { return }
    let payload = [Self.key: json]
    try? session.updateApplicationContext(payload)
    if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 {
      // Only the newest is worth a wake-up.
      for transfer in session.outstandingUserInfoTransfers where transfer.isCurrentComplicationInfo {
        transfer.cancel()
      }
      session.transferCurrentComplicationUserInfo(payload)
    }
  }

  func session(
    _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?
  ) {
    guard state == .activated else { return }
    queue.async {
      guard let json = self.pending else { return }
      self.pending = nil
      self.deliver(json, session)
    }
  }

  func sessionDidBecomeInactive(_ session: WCSession) {}

  /// After switching to another watch: activate again for the new one.
  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }
}
