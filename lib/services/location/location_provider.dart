import 'dart:async';

/// Platform-independent location permission state (PRD §12.2).
///
/// The names mirror the operating systems' own states so a readiness line can
/// be rendered without re-interpreting a plugin enum. "Approximate only" is
/// surfaced by the provider's diagnostics, never treated as precise.
enum LocationPermissionState {
  /// The user has not been asked yet.
  notDetermined,

  /// Denied for now; the user can still be asked.
  denied,

  /// Denied permanently; only the system settings can change it.
  deniedForever,

  /// Granted while the app is visible ("While using the app").
  whileInUse,

  /// Granted at all times ("Allow all the time" / "Always").
  always;

  /// Whether a fix can be obtained at all.
  bool get granted => this == whileInUse || this == always;

  /// Whether fixes can continue when the screen is locked and another app is
  /// in front. On Android this is the "Allow all the time" grant; on iOS it is
  /// the "Always" grant plus the Location Updates background mode.
  bool get allowsBackground => this == always;
}

/// Horizontal accuracy band requested from the platform (PRD §12.6).
enum LocationAccuracyMode { high, balanced, low, passive }

/// iOS activity-type hint used to pick the right sensor/CPU trade-off.
/// Ignored on Android.
enum LocationActivityType { other, automotive, fitness, navigation, airborne }

/// One location fix, free of platform types (PRD §12.2).
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.timestamp,
    required this.accuracyMeters,
    this.altitudeMeters,
    this.speedMetersPerSecond,
    this.headingDegrees,
    this.isMocked = false,
  });

  final double latitude;
  final double longitude;

  /// When the fix was taken (UTC) — the sensor sample time, never the delivery
  /// time. Fix age must measure the sample, not the transport (PRD §8.3).
  final DateTime timestamp;

  /// Horizontal accuracy in metres, exactly as reported by the platform. The
  /// meaning differs between Android and iOS; it is never a guarantee.
  final double accuracyMeters;

  final double? altitudeMeters;
  final double? speedMetersPerSecond;
  final double? headingDegrees;

  /// True when the platform flags the fix as coming from a mock provider.
  final bool isMocked;
}

/// The operating system's view of the background session (PRD §12.2).
///
/// The application must never assume [active] — iOS can suspend delivery at
/// any time without telling the app, which is reported as [suspended].
enum BackgroundSessionState {
  /// No session is running.
  inactive,

  /// The platform is delivering updates.
  active,

  /// A session exists but the platform has paused delivery. The app shows
  /// monitoring as limited; it never claims to be watching.
  suspended,
}

/// The battery and quality policy applied to the underlying session
/// (PRD §12.6).
///
/// Every number here is an engineering default, not a calibrated result. They
/// must be re-measured on reference devices before any battery claim is
/// published. Nothing in this class persists or transmits a location.
class BatteryPolicy {
  const BatteryPolicy({
    required this.accuracy,
    required this.distanceFilterMeters,
    required this.interval,
    this.activityType = LocationActivityType.fitness,
    this.allowBackground = true,
    this.pauseAutomatically = false,
    this.showBackgroundIndicator = true,
  });

  final LocationAccuracyMode accuracy;

  /// Minimum movement before another fix is delivered.
  final int distanceFilterMeters;

  /// Requested interval between fixes (Android `intervalDuration`; iOS uses
  /// [distanceFilterMeters] and the accuracy band instead).
  final Duration interval;

  final LocationActivityType activityType;

  /// Whether updates may continue with the screen locked.
  final bool allowBackground;

  /// iOS: whether Core Location may pause updates on its own. Rider Guard
  /// keeps this false and decides the cadence itself (PRD §12.4).
  final bool pauseAutomatically;

  /// iOS: whether the blue background-location indicator is shown. Always on:
  /// the rider must be able to see that monitoring is running.
  final bool showBackgroundIndicator;

  /// Distance to a relevant feature at or below which the closer, more
  /// frequent policy applies.
  static const double nearFeatureMeters = 1000;

  /// Moving and near a feature: highest fidelity. This is the only policy
  /// that must never be relaxed, because a warning depends on it.
  static const BatteryPolicy movingNear = BatteryPolicy(
    accuracy: LocationAccuracyMode.high,
    distanceFilterMeters: 10,
    interval: Duration(seconds: 5),
    activityType: LocationActivityType.fitness,
  );

  /// Moving but far from every known feature: keep accuracy, relax cadence.
  static const BatteryPolicy movingFar = BatteryPolicy(
    accuracy: LocationAccuracyMode.high,
    distanceFilterMeters: 25,
    interval: Duration(seconds: 10),
    activityType: LocationActivityType.fitness,
  );

  /// Stationary: lowest cadence. Position is not changing, so sampling faster
  /// only drains the battery.
  static const BatteryPolicy stationary = BatteryPolicy(
    accuracy: LocationAccuracyMode.balanced,
    distanceFilterMeters: 20,
    interval: Duration(seconds: 30),
    activityType: LocationActivityType.other,
  );

  /// Picks a policy from how the rider is actually moving.
  ///
  /// [distanceToNearestFeatureM] is null when no feature is loadable, in which
  /// case the rider is treated as far from every feature.
  static BatteryPolicy forContext({
    required bool moving,
    required double? distanceToNearestFeatureM,
  }) {
    final near = distanceToNearestFeatureM != null &&
        distanceToNearestFeatureM <= nearFeatureMeters;
    if (!moving) return stationary;
    return near ? movingNear : movingFar;
  }

  /// Wire representation for the native bridge. Keys are stable and documented
  /// in the background-lifecycle guide.
  Map<String, Object?> toWire() => <String, Object?>{
        'accuracy': accuracy.name,
        'distanceFilterMeters': distanceFilterMeters,
        'intervalMs': interval.inMilliseconds,
        'activityType': activityType.name,
        'allowBackground': allowBackground,
        'pauseAutomatically': pauseAutomatically,
        'showBackgroundIndicator': showBackgroundIndicator,
      };
}

/// A point-in-time diagnostics snapshot (PRD §12.2).
///
/// It describes the *provider*, never the rider's travel: no coordinates are
/// included and nothing here leaves the device (PRD §13).
class LocationDiagnostics {
  const LocationDiagnostics({
    required this.provider,
    required this.sessionActive,
    required this.sessionState,
    required this.permission,
    required this.serviceEnabled,
    required this.fixCount,
    this.approximateOnly = false,
    this.lastFixAt,
    this.lastError,
  });

  /// The concrete provider name, for the diagnostics screen.
  final String provider;

  final bool sessionActive;
  final BackgroundSessionState sessionState;
  final LocationPermissionState permission;
  final bool serviceEnabled;
  final int fixCount;

  /// True when the platform granted only coarse/approximate location.
  final bool approximateOnly;

  /// When the most recent fix was sampled (UTC), if any.
  final DateTime? lastFixAt;

  /// The most recent error, if any. Contains no coordinates.
  final String? lastError;
}

/// Raised when the provider cannot be used on this device. Carries an
/// actionable message and never a coordinate.
class LocationProviderException implements Exception {
  const LocationProviderException(this.message);

  final String message;

  @override
  String toString() => 'LocationProviderException: $message';
}

/// The single platform-independent location contract (PRD §12.2).
///
/// The monitoring lifecycle owns exactly one instance. It is deliberately not
/// a widget: the session must survive the Flutter interface being closed, and
/// re-attaching to the interface must never start a second session.
abstract class LocationProvider {
  /// Concrete provider name for diagnostics and test assertions.
  String get name;

  /// Whether the device's location service (GPS) is switched on.
  Future<bool> isServiceEnabled();

  /// Current permission without prompting.
  Future<LocationPermissionState> checkPermission();

  /// Asks for permission. When [background] is true the provider performs
  /// whatever the platform allows and reports honestly whether the
  /// all-the-time grant is still missing — on Android 11+ that requires a trip
  /// to system settings, which the caller must explain to the rider
  /// (PRD §12.3).
  Future<LocationPermissionState> requestPermission({bool background = false});

  /// Opens the system screen where permission / battery settings can change.
  Future<void> openLocationSettings();

  /// Whether a session is currently running according to the platform.
  bool get sessionActive;

  /// The stream of fixes. Broadcast: several consumers may listen, and a
  /// dropped listener never stops the session.
  Stream<LocationFix> get fixes;

  /// The platform's view of the background session.
  Stream<BackgroundSessionState> get sessionState;

  /// Starts the active session with [policy]. Idempotent: calling it while a
  /// session is already active applies the policy but never starts a second
  /// session.
  Future<void> startSession(BatteryPolicy policy);

  /// Applies a new battery/quality policy to a running session.
  Future<void> applyPolicy(BatteryPolicy policy);

  /// Stops the session and releases the platform resources.
  Future<void> stopSession();

  /// Current diagnostics snapshot.
  Future<LocationDiagnostics> diagnostics();

  /// Releases everything. Does not stop a running session — [stopSession] is
  /// the explicit, user-visible action.
  Future<void> dispose();
}
