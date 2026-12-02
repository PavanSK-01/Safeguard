import CoreLocation
import Flutter
import UIKit

/// The battery/quality policy received from the Dart `BatteryPolicy.toWire`
/// contract. Mirrors the Android `LocationPolicy` (PRD §12.6).
struct LocationPolicy {
  let accuracy: String
  let distanceFilterMeters: Double
  let intervalMs: Int
  let activityType: String
  let allowBackground: Bool
  let pauseAutomatically: Bool
  let showBackgroundIndicator: Bool

  /// Matches Dart `BatteryPolicy.movingFar`: the "far from a feature" case.
  static let fallback = LocationPolicy(
    accuracy: "high",
    distanceFilterMeters: 25,
    intervalMs: 10_000,
    activityType: "fitness",
    allowBackground: true,
    pauseAutomatically: false,
    showBackgroundIndicator: true
  )

  static func from(_ raw: [String: Any]?) -> LocationPolicy {
    guard let map = raw else { return fallback }
    return LocationPolicy(
      accuracy: map["accuracy"] as? String ?? fallback.accuracy,
      distanceFilterMeters: (map["distanceFilterMeters"] as? NSNumber)?.doubleValue
        ?? fallback.distanceFilterMeters,
      intervalMs: (map["intervalMs"] as? NSNumber)?.intValue ?? fallback.intervalMs,
      activityType: map["activityType"] as? String ?? fallback.activityType,
      allowBackground: map["allowBackground"] as? Bool ?? fallback.allowBackground,
      pauseAutomatically: map["pauseAutomatically"] as? Bool ?? fallback.pauseAutomatically,
      showBackgroundIndicator: map["showBackgroundIndicator"] as? Bool
        ?? fallback.showBackgroundIndicator
    )
  }
}

/// The Flutter <-> iOS bridge for the native location session (PRD §12.4).
///
/// It implements exactly the surface `NativeLocationProvider` expects, so the
/// Dart side is identical on both platforms:
///
///  - `MethodChannel("de.krefeld.rider_guard/location")`
///      isServiceEnabled, checkPermission, requestPermission, openLocationSettings,
///      sessionActive, startSession, applyPolicy, stopSession, diagnostics
///  - `EventChannel("de.krefeld.rider_guard/location_fixes")`
///  - `EventChannel("de.krefeld.rider_guard/location_session")`
///
/// The manager keeps delivering fixes with the screen locked while Flink is in
/// front, because the app declares the Location Updates background mode and
/// keeps `allowsBackgroundLocationUpdates` on. iOS may still suspend or
/// terminate the app; that is reported as `suspended`, never as success.
///
/// Nothing here persists or transmits a fix: coordinates go straight to the
/// live event sink.
class LocationPlugin: NSObject, FlutterPlugin, CLLocationManagerDelegate {

  // MARK: Registration

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = LocationPlugin(messenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: instance.methodChannel)
  }

  // MARK: State

  private let methodChannel: FlutterMethodChannel
  private let fixEventChannel: FlutterEventChannel
  private let sessionEventChannel: FlutterEventChannel

  private let manager = CLLocationManager()

  private var fixSink: FlutterEventSink?
  private var sessionSink: FlutterEventSink?

  private var sessionActive = false
  private var sessionState = "inactive"
  private var fixCount = 0
  private var lastFixAt: Date?
  private var lastError: String?
  private var approximateOnly = false
  private var policy = LocationPolicy.fallback

  private var fixHandler: FixStreamHandler?
  private var sessionHandler: SessionStreamHandler?

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: "de.krefeld.rider_guard/location", binaryMessenger: messenger)
    fixEventChannel = FlutterEventChannel(
      name: "de.krefeld.rider_guard/location_fixes", binaryMessenger: messenger)
    sessionEventChannel = FlutterEventChannel(
      name: "de.krefeld.rider_guard/location_session", binaryMessenger: messenger)
    super.init()

    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest

    let fix = FixStreamHandler(plugin: self)
    let session = SessionStreamHandler(plugin: self)
    fixHandler = fix
    sessionHandler = session
    fixEventChannel.setStreamHandler(fix)
    sessionEventChannel.setStreamHandler(session)
  }

  // MARK: FlutterPlugin

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isServiceEnabled":
      result(CLLocationManager.locationServicesEnabled())
    case "checkPermission":
      result(currentPermissionState())
    case "requestPermission":
      let args = call.arguments as? [String: Any]
      requestPermission(background: (args?["background"] as? Bool) ?? false, result: result)
    case "openLocationSettings":
      openLocationSettings()
      result(nil)
    case "sessionActive":
      result(sessionActive)
    case "startSession":
      startSession(call.arguments as? [String: Any])
      result(nil)
    case "applyPolicy":
      applyPolicy(call.arguments as? [String: Any])
      result(nil)
    case "stopSession":
      stopSession()
      result(nil)
    case "diagnostics":
      result(diagnosticsMap())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Session control

  private func startSession(_ raw: [String: Any]?) {
    policy = LocationPolicy.from(raw)
    apply(policy)
    // startUpdatingLocation is already running for an existing session; calling
    // it again is harmless and never starts a second acquisition.
    manager.startUpdatingLocation()
    sessionActive = true
    publishSessionState("active")
  }

  private func applyPolicy(_ raw: [String: Any]?) {
    policy = LocationPolicy.from(raw)
    guard sessionActive else { return }
    apply(policy)
    if !CLLocationManager.locationServicesEnabled() {
      // Nothing to reconfigure; the session stays as it was.
      return
    }
  }

  private func stopSession() {
    manager.stopUpdatingLocation()
    sessionActive = false
    publishSessionState("inactive")
  }

  /// Maps the policy onto Core Location. Accuracy is never relaxed below what
  /// the policy asks for (PRD §12.6).
  private func apply(_ policy: LocationPolicy) {
    manager.desiredAccuracy = accuracyConstant(policy.accuracy)
    manager.distanceFilter = max(policy.distanceFilterMeters, 0)
    manager.activityType = activityConstant(policy.activityType)
    manager.pausesLocationUpdatesAutomatically = policy.pauseAutomatically
    manager.allowsBackgroundLocationUpdates = policy.allowBackground
    manager.showsBackgroundLocationIndicator = policy.showBackgroundIndicator
  }

  private func accuracyConstant(_ mode: String) -> CLLocationAccuracy {
    switch mode {
    case "balanced": return kCLLocationAccuracyNearestTenMeters
    case "low": return kCLLocationAccuracyHundredMeters
    case "passive": return kCLLocationAccuracyThreeKilometers
    default: return kCLLocationAccuracyBest
    }
  }

  private func activityConstant(_ type: String) -> CLActivityType {
    switch type {
    case "automotive": return .automotiveNavigation
    case "fitness": return .fitness
    case "navigation": return .otherNavigation
    case "airborne": return .airborne
    default: return .other
    }
  }

  // MARK: Permissions

  private func requestPermission(background: Bool, result: @escaping FlutterResult) {
    let status = manager.authorizationStatus
    // The delegate reports the outcome; the Dart caller re-reads the state, so
    // resolving immediately with the current value would be misleading.
    if background {
      if status == .authorizedAlways {
        result(currentPermissionState())
        return
      }
      manager.requestAlwaysAuthorization()
    } else {
      if status == .authorizedWhenInUse || status == .authorizedAlways {
        result(currentPermissionState())
        return
      }
      manager.requestWhenInUseAuthorization()
    }
    // Report the state at the moment the prompt is raised; the rider action is
    // asynchronous and the readiness list re-checks on resume.
    result(currentPermissionState())
  }

  private func currentPermissionState() -> String {
    switch manager.authorizationStatus {
    case .authorizedAlways:
      return "always"
    case .authorizedWhenInUse:
      return "whileInUse"
    case .notDetermined:
      return "notDetermined"
    case .denied, .restricted:
      // iOS cannot re-prompt after a denial; only Settings can change it.
      return "deniedForever"
    @unknown default:
      return "denied"
    }
  }

  private func openLocationSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    if UIApplication.shared.canOpenURL(url) {
      UIApplication.shared.open(url)
    }
  }

  // MARK: CLLocationManagerDelegate

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    for location in locations {
      // Negative horizontal accuracy marks an invalid fix. Forwarding it would
      // let the Dart quality filter treat it as precise, so it is dropped.
      guard location.horizontalAccuracy >= 0 else {
        lastError = "Discarded an invalid location fix."
        continue
      }
      fixCount += 1
      lastFixAt = location.timestamp
      lastError = nil

      let timestampMs = Int(location.timestamp.timeIntervalSince1970 * 1000)
      var payload: [String: Any?] = [
        "latitude": location.coordinate.latitude,
        "longitude": location.coordinate.longitude,
        "timestampMs": timestampMs,
        "accuracyMeters": location.horizontalAccuracy,
        "altitudeMeters": location.altitude,
        // Core Location reports a negative speed/course when it is unknown.
        "speedMetersPerSecond": location.speed >= 0 ? location.speed : nil,
        "headingDegrees": location.course >= 0 ? location.course : nil,
        // iOS exposes no mock-location flag to third-party apps.
        "isMocked": false,
      ]
      payload = payload.compactMapValues { $0 }
      fixSink?(payload)
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    lastError = "Location error: \(error.localizedDescription)"
  }

  func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
    // The system paused delivery; monitoring is limited, not working.
    publishSessionState("suspended")
  }

  func locationManagerDidResumeLocationUpdates(_ manager: CLLocationManager) {
    publishSessionState("active")
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // Nothing to push: permission is read on demand, and the live state is
    // re-checked when the Flutter interface resumes.
  }

  // MARK: Session state

  private func publishSessionState(_ state: String) {
    sessionState = state
    sessionActive = state == "active"
    sessionSink?(["sessionState": state])
  }

  // MARK: Diagnostics

  private func diagnosticsMap() -> [String: Any?] {
    return [
      "sessionActive": sessionActive,
      "sessionState": sessionState,
      "permission": currentPermissionState(),
      "serviceEnabled": CLLocationManager.locationServicesEnabled(),
      "fixCount": fixCount,
      "approximateOnly": approximateOnly,
      "lastFixAtMs": lastFixAt.map { Int($0.timeIntervalSince1970 * 1000) },
      "lastError": lastError,
    ]
  }

  // MARK: Stream handlers

  fileprivate func attachFixSink(_ sink: FlutterEventSink?) {
    fixSink = sink
  }

  fileprivate func attachSessionSink(_ sink: FlutterEventSink?) {
    sessionSink = sink
    // Replay the current state so a listener that attaches after the session
    // started still learns it is running.
    if sink != nil { sink?(["sessionState": sessionState]) }
  }
}

/// Fixes event channel. Holds the plugin weakly so the channel never keeps the
/// engine alive on its own.
private final class FixStreamHandler: NSObject, FlutterStreamHandler {
  private weak var plugin: LocationPlugin?

  init(plugin: LocationPlugin) {
    self.plugin = plugin
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    plugin?.attachFixSink(events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    plugin?.attachFixSink(nil)
    return nil
  }
}

/// Session-state event channel.
private final class SessionStreamHandler: NSObject, FlutterStreamHandler {
  private weak var plugin: LocationPlugin?

  init(plugin: LocationPlugin) {
    self.plugin = plugin
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    plugin?.attachSessionSink(events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    plugin?.attachSessionSink(nil)
    return nil
  }
}
