import 'dart:async';

import 'package:flutter/foundation.dart';

import '../alert/alert_engine.dart';
import '../domain/geodesy.dart';
import '../geometry/geometry_loader.dart';
import '../models/zone.dart';
import '../settings/app_settings.dart';
import 'location/location_provider.dart';
import 'location/location_provider_factory.dart';
import 'location_filter.dart';
import 'notification_service.dart';

/// Severity of a single readiness check.
enum ReadinessStatus { ready, warning, blocked }

/// The three states the monitoring card may show.
///
/// [limited] exists so the app can never claim a rider is protected while it
/// cannot reliably determine their position or the restricted-zone boundaries.
enum MonitoringState { off, ready, limited }

/// One line of the safety-readiness indicator.
class ReadinessItem {
  const ReadinessItem({
    required this.label,
    required this.detail,
    required this.status,
  });

  final String label;
  final String detail;
  final ReadinessStatus status;
}

/// Owns the monitoring lifecycle: permission, the location session, GPS-quality
/// gating, adaptive battery policy, alert evaluation and warning delivery.
///
/// The subscription lives here, not in the widget tree, so monitoring continues
/// when the interface is closed and re-opening it re-attaches to the same
/// session instead of starting a second one (PRD §12.2). Acquisition is
/// delegated to a [LocationProvider]; the decision kernel stays pure Dart.
///
/// It never claims protection when verified geometry is missing, when the fix
/// is too poor to trust, or when the platform has paused background delivery.
class MonitoringController extends ChangeNotifier {
  MonitoringController({
    required NotificationService notifications,
    required AppSettings settings,
    LocationProvider? locationProvider,
    GeometryLoader geometryLoader = const GeometryLoader(),
    LocationFilter locationFilter = const LocationFilter(),
    DateTime Function()? clock,
  })  : _notifications = notifications,
        _settings = settings,
        _location = locationProvider ?? defaultLocationProvider(),
        _geometryLoader = geometryLoader,
        _locationFilter = locationFilter,
        _clock = clock ?? DateTime.now {
    _settings.addListener(_onSettingsChanged);
  }

  final NotificationService _notifications;
  final AppSettings _settings;
  final LocationProvider _location;
  final GeometryLoader _geometryLoader;
  final LocationFilter _locationFilter;
  final DateTime Function() _clock;

  StreamSubscription<LocationFix>? _fixSub;
  StreamSubscription<BackgroundSessionState>? _stateSub;
  Timer? _stalenessTimer;
  AlertEngine? _engine;

  bool _monitoring = false;
  bool _initializing = false;
  bool _gpsServiceEnabled = false;
  bool _permissionGranted = false;
  bool _backgroundPermission = false;
  bool _notificationsEnabled = true;
  bool _gpsStale = false;
  bool _backgroundSuspended = false;
  bool _approximateOnly = false;
  bool _moving = false;

  String _status = 'Monitoring is off';
  double? _accuracyMeters;
  double? _latitude;
  double? _longitude;
  DateTime? _lastFixAt;
  String? _qualityWarning;
  String? _lastAlertText;
  String? _lastAlertKey;
  String? _nearestInfo;
  double? _nearestDistanceM;
  int _fixCount = 0;

  BatteryPolicy _policy = BatteryPolicy.movingFar;
  _MovementSample? _lastMovementSample;

  GeometryDataset _dataset = GeometryDataset.empty;
  List<ReadinessItem> _readiness = const <ReadinessItem>[];

  bool get monitoring => _monitoring;
  bool get initializing => _initializing;
  bool get gpsServiceEnabled => _gpsServiceEnabled;
  bool get permissionGranted => _permissionGranted;
  bool get backgroundPermission => _backgroundPermission;
  bool get notificationsEnabled => _notificationsEnabled;
  bool get gpsStale => _gpsStale;

  /// True when the operating system paused background delivery. Reported
  /// honestly rather than treated as an app defect (PRD §12.4).
  bool get backgroundSuspended => _backgroundSuspended;

  /// True when the platform granted only coarse location. Warnings still work
  /// but are less precise, and the rider is told (PRD §12.3).
  bool get approximateOnly => _approximateOnly;

  /// Whether the rider appears to be moving; drives the adaptive policy.
  bool get moving => _moving;

  /// Name of the active acquisition provider, for the diagnostics screen.
  String get locationProviderName => _location.name;

  bool get alertsEnabled => _dataset.enablesAlerts;
  String get status => _status;
  double? get accuracyMeters => _accuracyMeters;
  double? get latitude => _latitude;
  double? get longitude => _longitude;
  DateTime? get lastFixAt => _lastFixAt;
  String? get qualityWarning => _qualityWarning;
  String? get lastAlertText => _lastAlertText;
  String? get nearestInfo => _nearestInfo;
  int get fixCount => _fixCount;
  GeometryDataset get dataset => _dataset;
  List<ReadinessItem> get readiness => _readiness;

  /// How many readiness checks pass, and how many there are in total.
  int get readyCheckCount =>
      _readiness.where((item) => item.status == ReadinessStatus.ready).length;
  int get totalCheckCount => _readiness.length;

  AppSettings get settings => _settings;
  NotificationService get notifications => _notifications;

  /// True only when monitoring is running, geometry is verified and the last
  /// fix was usable. This is the single "the rider is protected" signal.
  bool get protectionActive =>
      _monitoring &&
      _dataset.enablesAlerts &&
      !_gpsStale &&
      !_backgroundSuspended &&
      _qualityWarning == null;

  /// The state the monitoring card shows: off, ready or limited.
  MonitoringState get monitoringState {
    if (!_monitoring) return MonitoringState.off;
    return protectionActive ? MonitoringState.ready : MonitoringState.limited;
  }

  /// Why alerts are unavailable while monitoring is running.
  ///
  /// Never invents a reason: each line maps to a concrete, measured condition.
  String? get limitationReason {
    if (_monitoring && !protectionActive) {
      if (!_dataset.enablesAlerts) {
        return 'Street geometry is not installed.';
      }
      if (!_gpsServiceEnabled) {
        return 'Location services are turned off.';
      }
      // Suspension is the root cause; staleness is only its symptom, so it is
      // named first (PRD §12.4).
      if (_backgroundSuspended) {
        return 'The system paused background location updates.';
      }
      if (_gpsStale) return 'GPS signal lost.';
      if (_qualityWarning != null) return 'Location accuracy is insufficient.';
      if (!_backgroundPermission) {
        return 'Background location permission is missing.';
      }
      if (!_notificationsEnabled) return 'Notifications are disabled.';
      return 'Waiting for a usable GPS fix.';
    }
    return null;
  }

  /// Red only for a state the rider cannot recover from by moving or waiting —
  /// missing street geometry. Every other limitation is temporary and shown in
  /// amber.
  ReadinessStatus get limitationSeverity => _dataset.enablesAlerts
      ? ReadinessStatus.warning
      : ReadinessStatus.blocked;

  /// Every platform call is bounded so a slow or unavailable plugin can never
  /// block the primary action or leave the app stuck.
  static const Duration platformTimeout = Duration(seconds: 3);

  /// Speed at or above which the rider is treated as moving (m/s ≈ 3 km/h).
  /// Engineering default, uncalibrated.
  static const double movingSpeedThresholdMps = 0.8;

  Future<void> initialize() async {
    if (_initializing) return;
    _initializing = true;
    notifyListeners();
    // Load geometry first so the readiness indicator is accurate as early as
    // possible. Platform setup must never block the rider's primary action, and
    // a stalled asset read must never trap the app on a loading state.
    try {
      _dataset = await _geometryLoader.load().timeout(platformTimeout);
    } catch (_) {
      _dataset = GeometryDataset.empty;
    }
    _rebuildEngine();
    _initializing = false;
    notifyListeners();
    await refreshReadiness();
    await _settings.load();
    await _notifications.initialize();
    await _reconcileSession();
  }

  /// Re-attaches to a session that survived the Flutter interface closing.
  ///
  /// This is the guarantee that re-opening the interface never creates a second
  /// monitoring session: if the native session is already running, we only
  /// subscribe to its fixes.
  Future<void> _reconcileSession() async {
    if (_monitoring) return;
    LocationDiagnostics diag;
    try {
      diag = await _location.diagnostics().timeout(platformTimeout);
    } catch (_) {
      return;
    }
    if (!diag.sessionActive) return;
    _attachSession();
    _monitoring = true;
    _gpsStale = diag.lastFixAt == null;
    _lastFixAt = diag.lastFixAt;
    _fixCount = diag.fixCount;
    _backgroundSuspended =
        diag.sessionState == BackgroundSessionState.suspended;
    _status = 'Monitoring active';
    notifyListeners();
  }

  Future<void> refreshReadiness() async {
    LocationDiagnostics? diag;
    try {
      diag = await _location.diagnostics().timeout(platformTimeout);
    } catch (_) {
      diag = null;
    }
    _gpsServiceEnabled = diag?.serviceEnabled ?? false;
    final permission = diag?.permission ?? LocationPermissionState.denied;
    _permissionGranted = permission.granted;
    _backgroundPermission = permission.allowsBackground;
    _approximateOnly = diag?.approximateOnly ?? false;

    var bannersEnabled = true;
    try {
      bannersEnabled = await _notifications
          .notificationsEnabled()
          .timeout(platformTimeout);
    } catch (_) {
      bannersEnabled = true;
    }
    _notificationsEnabled = bannersEnabled;

    // The checks, in the order the rider meets them.
    _readiness = <ReadinessItem>[
      gpsItem(_gpsServiceEnabled),
      locationPermissionItem(permission),
      if (permission.granted) precisionItem(_approximateOnly),
      backgroundPermissionItem(permission),
      notificationItem(bannersEnabled),
      geometryItem(_dataset),
    ];
    notifyListeners();
  }

  /// Mapping from the device's GPS service state to a readiness line.
  static ReadinessItem gpsItem(bool enabled) => ReadinessItem(
        label: 'GPS',
        detail: enabled
            ? 'Location services available'
            : 'Location services unavailable',
        status: enabled ? ReadinessStatus.ready : ReadinessStatus.blocked,
      );

  /// Mapping from the app's location permission to a readiness line.
  static ReadinessItem locationPermissionItem(LocationPermissionState permission) {
    return ReadinessItem(
      label: 'Location permission',
      detail: permission.granted
          ? 'Granted'
          : 'Missing — open system settings to allow',
      status: permission.granted ? ReadinessStatus.ready : ReadinessStatus.blocked,
    );
  }

  /// Mapping from precise/approximate access to a readiness line (PRD §12.3).
  static ReadinessItem precisionItem(bool approximateOnly) => ReadinessItem(
        label: 'Location precision',
        detail: approximateOnly
            ? 'Approximate only — enable precise location for reliable warnings'
            : 'Precise',
        status:
            approximateOnly ? ReadinessStatus.warning : ReadinessStatus.ready,
      );

  /// Mapping from the background-location grant to a readiness line.
  static ReadinessItem backgroundPermissionItem(LocationPermissionState permission) {
    final always = permission.allowsBackground;
    return ReadinessItem(
      label: 'Background location',
      detail: always
          ? 'Allowed all the time'
          : 'Set to "Allow all the time" for warnings with the screen locked',
      status: always ? ReadinessStatus.ready : ReadinessStatus.warning,
    );
  }

  /// Mapping from the operating-system notification state to a readiness line.
  static ReadinessItem notificationItem(bool enabled) => ReadinessItem(
        label: 'Notifications',
        detail: enabled ? 'System banners enabled' : 'Disabled in system settings',
        status: enabled ? ReadinessStatus.ready : ReadinessStatus.warning,
      );

  /// Mapping from geometry readiness to a readiness line. This is the check
  /// that forbids any "protected" claim on unverified data.
  static ReadinessItem geometryItem(GeometryDataset dataset) => ReadinessItem(
        label: 'Zone geometry',
        detail: dataset.summary,
        status: dataset.enablesAlerts
            ? ReadinessStatus.ready
            : ReadinessStatus.blocked,
      );

  /// Mapping from the monitoring lifecycle to a readiness line.
  static ReadinessItem monitoringItem({required bool stale}) => ReadinessItem(
        label: 'Monitoring',
        detail: stale ? 'Active — waiting for a GPS fix' : 'Active',
        status: stale ? ReadinessStatus.warning : ReadinessStatus.ready,
      );

  Future<bool> start() async {
    if (_monitoring) return true;
    if (!await _ensureLocationPermission()) {
      await refreshReadiness();
      return false;
    }
    await _notifications.requestPermissions();

    try {
      await _location
          .startSession(_policy)
          .timeout(platformTimeout);
    } catch (error) {
      _status = 'Unable to start GPS: $error';
      notifyListeners();
      return false;
    }

    _attachSession();
    _monitoring = true;
    _gpsStale = false;
    _backgroundSuspended = false;
    _status = 'Monitoring active';
    _engine?.reset();
    _rebuildEngine();
    await refreshReadiness();
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    await _fixSub?.cancel();
    _fixSub = null;
    await _stateSub?.cancel();
    _stateSub = null;
    _stalenessTimer?.cancel();
    _stalenessTimer = null;
    final lastKey = _lastAlertKey;
    if (lastKey != null) {
      await _notifications.clearZoneAlert(lastKey);
      _lastAlertKey = null;
    }
    await _notifications.stopSpeaking();
    try {
      await _location.stopSession().timeout(platformTimeout);
    } catch (_) {
      // The session may already be gone; the user-visible outcome is the same.
    }
    _monitoring = false;
    _gpsStale = false;
    _backgroundSuspended = false;
    _status = 'Monitoring is off';
    _engine?.reset();
    await refreshReadiness();
    notifyListeners();
  }

  Future<void> toggle() async {
    if (_monitoring) {
      await stop();
    } else {
      await start();
    }
  }

  Future<void> openSystemSettings() async {
    try {
      await _location.openLocationSettings();
    } catch (_) {}
  }

  // --- internals -----------------------------------------------------------

  void _onSettingsChanged() => _rebuildEngine();

  void _rebuildEngine() {
    _engine = _dataset.zones.isEmpty
        ? null
        : AlertEngine(_dataset.zones, enabledBands: _settings.enabledBands);
  }

  /// Subscribes to the provider. Called from [start] and from
  /// [_reconcileSession]; never starts a session itself.
  void _attachSession() {
    _fixSub?.cancel();
    _fixSub = _location.fixes.listen(
      _onFix,
      onError: _onFixError,
      cancelOnError: false,
    );
    _stateSub?.cancel();
    _stateSub = _location.sessionState.listen(
      _onSessionState,
      onError: (Object _) {},
    );
    _startStalenessWatch();
  }

  Future<bool> _ensureLocationPermission() async {
    try {
      if (!await _location.isServiceEnabled().timeout(platformTimeout)) {
        _status = 'Turn on location services to start monitoring.';
        notifyListeners();
        return false;
      }
      var permission = await _location.checkPermission().timeout(platformTimeout);
      if (permission == LocationPermissionState.denied ||
          permission == LocationPermissionState.notDetermined) {
        permission = await _location
            .requestPermission()
            .timeout(const Duration(seconds: 60));
      }
      if (!permission.granted) {
        _status = 'Location permission is required before monitoring can start.';
        notifyListeners();
        return false;
      }
      _permissionGranted = true;
      return true;
    } catch (_) {
      _status = 'Location services are unavailable on this device.';
      notifyListeners();
      return false;
    }
  }

  void _onFix(LocationFix fix) {
    final now = _clock();
    _latitude = fix.latitude;
    _longitude = fix.longitude;
    _accuracyMeters = fix.accuracyMeters;
    _lastFixAt = fix.timestamp;
    _fixCount++;

    final quality = _locationFilter.check(
      accuracyMeters: fix.accuracyMeters,
      fixTime: fix.timestamp,
      now: now,
    );
    _qualityWarning = quality.reason;
    _gpsStale = false;
    _backgroundSuspended = false;

    if (quality.usable) {
      _updateNearest(fix.latitude, fix.longitude);
      _adaptPolicy(fix);
      _evaluate(fix, now);
    }
    notifyListeners();
  }

  void _onFixError(Object error) {
    _status = 'GPS error: $error';
    _gpsStale = true;
    notifyListeners();
  }

  void _onSessionState(BackgroundSessionState state) {
    final suspended = state == BackgroundSessionState.suspended;
    if (suspended == _backgroundSuspended) return;
    _backgroundSuspended = suspended;
    if (suspended) _gpsStale = true;
    notifyListeners();
  }

  void _evaluate(LocationFix fix, DateTime now) {
    final engine = _engine;
    if (engine == null || !_dataset.enablesAlerts) return;
    final event = engine.evaluate(
      AlertFix(
        latitude: fix.latitude,
        longitude: fix.longitude,
        time: now,
        accuracyMeters: fix.accuracyMeters,
        quality: _locationFilter.classify(
          accuracyMeters: fix.accuracyMeters,
          fixTime: fix.timestamp,
          now: now,
        ),
      ),
    );
    if (event == null) return;
    _lastAlertKey = event.dedupeKey;
    _lastAlertText = '${event.featureName} · ${event.distanceM.round()} m · '
        '${AlertBand.label(event.band)}';
    unawaited(
      _notifications.showZoneAlert(
        event,
        showBanner: _settings.banners,
        vibrate: _settings.vibration,
        speak: _settings.voice,
      ),
    );
  }

  /// Chooses the battery/quality policy from how the rider is moving and how
  /// close the nearest known feature is (PRD §12.6). Only the three discrete
  /// policies exist, so this cannot thrash between calls.
  void _adaptPolicy(LocationFix fix) {
    final moving = _computeMoving(fix);
    _moving = moving;
    final next = BatteryPolicy.forContext(
      moving: moving,
      distanceToNearestFeatureM: _nearestDistanceM,
    );
    if (identical(next, _policy)) return;
    _policy = next;
    unawaited(_applyPolicyQuietly(next));
  }

  Future<void> _applyPolicyQuietly(BatteryPolicy policy) async {
    try {
      await _location.applyPolicy(policy).timeout(platformTimeout);
    } catch (_) {
      // A failed policy change must never interrupt monitoring; the previous
      // policy keeps the session alive.
    }
  }

  bool _computeMoving(LocationFix fix) {
    final speed = fix.speedMetersPerSecond;
    if (speed != null && speed.isFinite) {
      _lastMovementSample = _MovementSample(
        fix.latitude,
        fix.longitude,
        fix.timestamp,
      );
      return speed >= movingSpeedThresholdMps;
    }
    final previous = _lastMovementSample;
    _lastMovementSample = _MovementSample(
      fix.latitude,
      fix.longitude,
      fix.timestamp,
    );
    if (previous == null) return true;
    final seconds =
        fix.timestamp.difference(previous.timestamp).inMilliseconds / 1000.0;
    if (seconds <= 0) return _moving;
    final metres = Geodesy.haversineMeters(
      previous.latitude,
      previous.longitude,
      fix.latitude,
      fix.longitude,
    );
    return metres / seconds >= movingSpeedThresholdMps;
  }

  void _updateNearest(double lat, double lon) {
    if (_dataset.zones.isEmpty) {
      _nearestInfo = null;
      _nearestDistanceM = null;
      return;
    }
    var best = double.infinity;
    Zone? nearest;
    for (final zone in _dataset.zones) {
      if (!AlertEngine.isAlertEligible(zone)) continue;
      final distance = ZoneEngine.distanceToZoneMeters(lat, lon, zone);
      if (distance < best) {
        best = distance;
        nearest = zone;
      }
    }
    _nearestDistanceM = nearest == null ? null : best;
    _nearestInfo = nearest == null
        ? null
        : 'Nearest restricted area: ${nearest.name} · ${best.round()} m';
  }

  void _startStalenessWatch() {
    _stalenessTimer?.cancel();
    _stalenessTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final last = _lastFixAt;
      if (last == null) {
        _gpsStale = true;
      } else {
        _gpsStale = _clock().difference(last) > _locationFilter.maxAge;
      }
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    _fixSub?.cancel();
    _stateSub?.cancel();
    _stalenessTimer?.cancel();
    // Detach only. The acquisition session is deliberately left running so
    // monitoring is independent of screen visibility; stopping it is the
    // explicit user action handled by [stop].
    unawaited(_location.dispose());
    super.dispose();
  }
}

/// A minimal movement sample held in RAM for the adaptive policy. Never
/// persisted or transmitted (PRD §13).
class _MovementSample {
  const _MovementSample(this.latitude, this.longitude, this.timestamp);

  final double latitude;
  final double longitude;
  final DateTime timestamp;
}
