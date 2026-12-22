import BackgroundTasks
import Flutter
import HealthKit
import UIKit
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private lazy var wake = BackgroundWake { [weak self] messenger in
    self?.registerChannels(messenger: messenger)
  }
  private let healthStore = HKHealthStore()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Both wake-ups must be set up at every launch, including the ones
    // they start in the background, and the refresh task before launching
    // finishes.
    wake.start()
    WatchGlance.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SteadyChannels") {
      registerChannels(messenger: registrar.messenger())
      wake.mainChannel = FlutterMethodChannel(
        name: BackgroundWake.channelName, binaryMessenger: registrar.messenger())
    }
  }

  /// The app's own channels, on the app's engine and on the short-lived
  /// background one.
  private func registerChannels(messenger: FlutterBinaryMessenger) {
    registerStorageChannel(messenger: messenger)
    registerGlanceChannel(messenger: messenger)
    registerAppChannel(messenger: messenger)
    registerHealthChannel(messenger: messenger)
  }

  /// `steady/health` channel: `saveGlucose([{time, mgdl, syncId,
  /// syncVersion}])` saves glucose samples in mg/dL to Apple Health, each
  /// tagged with HKMetadataKeySyncIdentifier and HKMetadataKeySyncVersion,
  /// so a reading saved again replaces its earlier sample instead of
  /// adding a copy (health_channel.dart, glucose_save.dart). The health
  /// plugin cannot set these keys. Errors: `invalid` for a malformed
  /// sample, `denied` when saving glucose is not allowed, `unavailable`
  /// while Health data is locked, `failed` otherwise.
  private func registerHealthChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "steady/health", binaryMessenger: messenger)
    let store = healthStore
    channel.setMethodCallHandler { call, result in
      guard call.method == "saveGlucose" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let invalid = FlutterError(code: "invalid", message: "Malformed glucose samples", details: nil)
      guard let items = call.arguments as? [[String: Any]],
        let type = HKQuantityType.quantityType(forIdentifier: .bloodGlucose)
      else {
        result(invalid)
        return
      }
      let unit = HKUnit(from: "mg/dL")
      var samples: [HKQuantitySample] = []
      for item in items {
        guard let time = item["time"] as? NSNumber,
          let mgdl = item["mgdl"] as? NSNumber,
          let syncId = item["syncId"] as? String,
          let version = item["syncVersion"] as? NSNumber,
          mgdl.doubleValue > 0, !syncId.isEmpty
        else {
          result(invalid)
          return
        }
        let date = Date(timeIntervalSince1970: time.doubleValue / 1000)
        samples.append(
          HKQuantitySample(
            type: type,
            quantity: HKQuantity(unit: unit, doubleValue: mgdl.doubleValue),
            start: date,
            end: date,
            metadata: [
              HKMetadataKeySyncIdentifier: syncId,
              HKMetadataKeySyncVersion: NSNumber(value: version.int64Value),
              HKMetadataKeyWasUserEntered: NSNumber(value: false),
            ]))
      }
      if samples.isEmpty {
        result(nil)
        return
      }
      store.save(samples) { _, error in
        DispatchQueue.main.async {
          guard let error else {
            result(nil)
            return
          }
          let code: String
          switch (error as? HKError)?.code {
          case .errorAuthorizationDenied?, .errorAuthorizationNotDetermined?:
            code = "denied"
          case .errorDatabaseInaccessible?, .errorHealthDataUnavailable?:
            code = "unavailable"
          default:
            code = "failed"
          }
          result(FlutterError(code: code, message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  /// `steady/app` channel: `version()` answers the installed bundle's
  /// version and build number, which the release pipeline sets
  /// (app_version.dart); `device()` the system ("iOS 18.1") and the
  /// model identifier ("iPhone16,2") for support reports.
  private func registerAppChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "steady/app", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "inFront":
        result(UIApplication.shared.applicationState == .active)
      case "version":
        let info = Bundle.main.infoDictionary ?? [:]
        result([
          "version": info["CFBundleShortVersionString"] as? String ?? "",
          "build": info["CFBundleVersion"] as? String ?? "",
        ])
      case "device":
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { raw in
          String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let device = UIDevice.current
        result([
          "system": "\(device.systemName) \(device.systemVersion)",
          "model": model,
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// `steady/glance` channel:
  ///
  /// - `publish(json)` keeps the widgets' snapshot (`GlanceSnapshot.toJson`
  ///   in steady_core) in the keychain group shared with the SteadyWidgets
  ///   extension (SharedGlanceStore.swift), asks WidgetKit to redraw them,
  ///   sends it to the Apple Watch app (WatchGlance.swift), and updates
  ///   the live view if it is running; `store(json)` does the same
  ///   without the widget redraw;
  /// - `liveSupport()`, `liveShow(json)` and `liveEnd()` drive the live
  ///   view on the Lock Screen and in the Dynamic Island
  ///   (LiveGlanceActivity.swift, live_activity_channel.dart).
  private func registerGlanceChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "steady/glance", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch (call.method, call.arguments) {
      case ("publish", let json as String), ("store", let json as String):
        var stored: FlutterError?
        do {
          try SharedGlanceStore.write(json)
          // Only `publish` redraws: outside the app every reload spends
          // the widgets' daily budget (WidgetRedrawGate in Dart decides).
          if call.method == "publish" {
            WidgetCenter.shared.reloadTimelines(ofKind: "SteadyGlucose")
          }
        } catch {
          stored = FlutterError(code: "glance_store", message: "\(error)", details: nil)
        }
        WatchGlance.shared.send(json)
        Task { @MainActor in
          await LiveGlanceActivity.update(json)
          result(stored)
        }
      case ("liveSupport", _):
        result(LiveGlanceActivity.support())
      case ("liveShow", let json as String):
        Task { @MainActor in
          do {
            result(try await LiveGlanceActivity.show(json))
          } catch {
            result(FlutterError(code: "live_show", message: "\(error)", details: nil))
          }
        }
      case ("liveEnd", _):
        Task { @MainActor in
          await LiveGlanceActivity.end()
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// `steady/storage` channel: `excludeFromBackup(path)` sets
  /// NSURLIsExcludedFromBackupKey on the glucose database directory.
  private func registerStorageChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "steady/storage", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "excludeFromBackup", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      var url = URL(fileURLWithPath: path, isDirectory: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(nil)
      } catch {
        result(FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil))
      }
    }
  }
}

/// Keeps the widgets fresh while Steady is closed. Two things wake the
/// app, and each time it syncs its active source once and writes a new
/// snapshot for the widgets (`WidgetRefresh` in steady_features, through
/// `steady/background`):
///
/// - HealthKit, when new glucose is saved to Apple Health (background
///   delivery). Helps when the sensor's app writes to Apple Health.
/// - A background app refresh task ([refreshTaskID]), which iOS runs when
///   it sees fit, at most every [refreshInterval]. Helps every source,
///   LibreLinkUp included, whose readings never reach Apple Health while
///   Steady is closed.
///
/// If the app's own engine is running (open, or suspended in the
/// background), it is asked to refresh. If iOS launched the app in the
/// background, a short-lived engine with no screen runs the Dart entry
/// point `backgroundRefresh` (main.dart) and is torn down when it says
/// it is done, or after [timeLimit].
final class BackgroundWake {
  static let channelName = "steady/background"
  static let timeLimit: TimeInterval = 25
  /// Also listed under BGTaskSchedulerPermittedIdentifiers in Info.plist.
  static let refreshTaskID = "io.github.aliaksandrkazarez.steady.refresh"
  static let refreshInterval: TimeInterval = 15 * 60

  /// The app engine's `steady/background` channel, once it exists.
  var mainChannel: FlutterMethodChannel?

  private let registerChannels: (FlutterBinaryMessenger) -> Void
  private let store = HKHealthStore()
  private var query: HKObserverQuery?
  private var headless: FlutterEngine?
  private var waiting: [() -> Void] = []

  init(registerChannels: @escaping (FlutterBinaryMessenger) -> Void) {
    self.registerChannels = registerChannels
  }

  func start() {
    startRefreshTask()
    startHealthObserver()
  }

  private func startRefreshTask() {
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: .main) {
      [weak self] task in
      guard let self else {
        task.setTaskCompleted(success: false)
        return
      }
      self.scheduleRefreshTask()
      var ended = false
      let end = { (ok: Bool) in
        if ended { return }
        ended = true
        task.setTaskCompleted(success: ok)
      }
      task.expirationHandler = { end(false) }
      self.refresh(reason: "task") { end(true) }
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.scheduleRefreshTask() }
    scheduleRefreshTask()
  }

  /// Asks iOS for the next refresh. A new request replaces the pending one.
  private func scheduleRefreshTask() {
    let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
    request.earliestBeginDate = Date(timeIntervalSinceNow: Self.refreshInterval)
    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      NSLog("Steady: no background refresh: \(error)")
    }
  }

  private func startHealthObserver() {
    guard query == nil, HKHealthStore.isHealthDataAvailable(),
      let glucose = HKObjectType.quantityType(forIdentifier: .bloodGlucose)
    else { return }
    let observer = HKObserverQuery(sampleType: glucose, predicate: nil) {
      [weak self] _, completion, error in
      guard error == nil, let self else {
        completion()
        return
      }
      DispatchQueue.main.async { self.refresh(reason: "health", completion) }
    }
    query = observer
    store.execute(observer)
    store.enableBackgroundDelivery(for: glucose, frequency: .immediate) { ok, error in
      if !ok { NSLog("Steady: no background delivery: \(String(describing: error))") }
    }
  }

  /// Refreshes the widgets, then calls [completion] once, at the latest
  /// after [timeLimit] (iOS gives a woken app about 30 seconds).
  private func refresh(reason: String, _ completion: @escaping () -> Void) {
    let state = UIApplication.shared.applicationState
    NSLog(
      "Steady: background wake (\(reason)), app state \(state.rawValue), engine \(mainChannel == nil ? "none" : "running")"
    )
    var called = false
    let finish = {
      if called { return }
      called = true
      completion()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeLimit, execute: finish)
    if let channel = mainChannel {
      // While the app's own Dart code is still starting the call is not
      // answered yet; its start-up sync writes a snapshot anyway.
      // Whether the app is on screen comes from here: Flutter's own
      // lifecycle state can still say "resumed" in the background.
      channel.invokeMethod(
        "refresh", arguments: ["inFront": state == .active, "reason": reason]
      ) { _ in finish() }
    } else if state == .background {
      runHeadless(finish)
    } else {
      // Launching into the foreground: the app engine syncs as it starts.
      finish()
    }
  }

  private func runHeadless(_ finish: @escaping () -> Void) {
    waiting.append(finish)
    if headless != nil { return }
    let engine = FlutterEngine(name: "steady-background", project: nil, allowHeadlessExecution: true)
    guard engine.run(withEntrypoint: "backgroundRefresh") else {
      endHeadless()
      return
    }
    GeneratedPluginRegistrant.register(with: engine)
    registerChannels(engine.binaryMessenger)
    let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      result(nil)
      if call.method == "done" { self?.endHeadless() }
    }
    headless = engine
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeLimit) { [weak self] in
      self?.endHeadless()
    }
  }

  private func endHeadless() {
    headless?.destroyContext()
    headless = nil
    let done = waiting
    waiting = []
    done.forEach { $0() }
  }
}
