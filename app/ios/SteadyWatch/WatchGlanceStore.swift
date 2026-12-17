import Foundation

/// Where the watch keeps the phone's latest snapshot: in the app's own
/// defaults for the pages, and in the keychain group shared with the
/// complications (SharedGlanceStore.swift), which can't read the app's
/// defaults without an App Group.
enum WatchGlanceStore {
  /// The key the phone sends the snapshot's JSON under (WatchGlance.swift).
  static let key = "glance"

  static func read() -> Glance? {
    #if DEBUG
      if let fixture = fixture() { return fixture }
    #endif
    guard let json = UserDefaults.standard.string(forKey: key) ?? SharedGlanceStore.read()
    else { return nil }
    return Glance.decode(Data(json.utf8))
  }

  static func write(_ json: String) {
    UserDefaults.standard.set(json, forKey: key)
    try? SharedGlanceStore.write(json)
  }

  #if DEBUG
    /// For simulator screenshots: `SIMCTL_CHILD_STEADY_GLANCE_FIXTURE=<path
    /// to a fixture JSON> xcrun simctl launch ...` shows that snapshot, as
    /// it reads when it was made.
    static func fixture() -> Glance? {
      guard let path = ProcessInfo.processInfo.environment["STEADY_GLANCE_FIXTURE"],
        let data = FileManager.default.contents(atPath: path)
      else { return nil }
      return Glance.decode(data)
    }

    static var fixtureDate: Date? { fixture()?.generatedAt }
  #else
    static var fixtureDate: Date? { nil }
  #endif
}
