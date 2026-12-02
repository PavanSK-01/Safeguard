import '../domain/coordinates.dart';
import '../domain/spatial_index.dart';
import '../models/zone.dart';
import 'alert_band.dart';
import 'alert_event.dart';
import 'alert_messages.dart';
import 'alert_stage.dart';

export 'alert_band.dart';

/// An incoming fix plus the quality metadata the alert decision depends on
/// (PRD §8.2, §15.6). Kept free of platform types so the engine stays headless.
class AlertFix {
  const AlertFix({
    required this.latitude,
    required this.longitude,
    required this.time,
    this.accuracyMeters,
    this.quality = FixQuality.good,
    this.directionTrusted = false,
  });

  final double latitude;
  final double longitude;
  final DateTime time;
  final double? accuracyMeters;
  final FixQuality quality;

  /// Whether the approach direction is trustworthy enough to say "ahead".
  /// False in the MVP proximity model (PRD §8.5).
  final bool directionTrusted;
}

/// Per-feature alert bookkeeping for the state machine (PRD §11.3).
class _FeatureAlertState {
  AlertStage stage = AlertStage.clear;
  DateTime? notifiedAt;
}

/// The alert state machine: a pure decision kernel with no GPS, notifications
/// or internal clock.
///
/// Feed it a fix and it decides whether a *new* warning is due, applying
/// hysteresis, de-duplication, re-arming and location-quality gating. The same
/// kernel serves the live GPS pipeline and the desk simulator.
class AlertEngine {
  AlertEngine(
    this.zones, {
    this.horizonM = AlertBand.early,
    this.cooldown = const Duration(minutes: 5),
    Set<double>? enabledBands,
    this.packVersion = 'unversioned',
    this.locationMarginM = 0,
    this.geometryMarginM = 0,
    this.rearmMarginM = 150,
    this.routeMatchingAvailable = false,
    bool prefilter = true,
  })  : enabledBands = enabledBands ?? allBands,
        _index = prefilter && zones.isNotEmpty
            ? SpatialIndex<Zone>(
                items: zones,
                boundsOf: (zone) => zone.geometry.bounds,
              )
            : null;

  /// Every warning stage, enabled by default.
  static final Set<double> allBands = <double>{
    AlertBand.early,
    AlertBand.approach,
    AlertBand.immediate,
  };

  final List<Zone> zones;

  /// Maximum distance at which a warning may be raised, before margins.
  final double horizonM;

  /// The warning stages that are allowed to fire. Each stage is independent:
  /// disabling the 500 m stage never disables the closer ones.
  final Set<double> enabledBands;

  /// Minimum delay before the same stage may warn again.
  final Duration cooldown;

  /// Regional-pack version, part of the de-duplication key.
  final String packVersion;

  /// Calibrated location-uncertainty margin added to the trigger range
  /// (PRD §8.4). Engineering threshold, not a guarantee. Defaults to zero and
  /// stays explicitly uncalibrated until real-world validation.
  final double locationMarginM;

  /// Calibrated geometry-source margin added to the trigger range (§8.4).
  /// Defaults to zero and stays explicitly uncalibrated.
  final double geometryMarginM;

  /// Distance beyond the trigger range by which the rider must move away
  /// before a feature is allowed to warn again (re-arm).
  final double rearmMarginM;

  /// Whether a validated road match exists. The MVP ships no road graph, so
  /// this is false and the engine can never produce an "ahead" warning: an
  /// untrusted direction must never be presented as a route distance
  /// (PRD §8.5, §11.2).
  final bool routeMatchingAvailable;

  /// Bounding-box prefilter over [zones] (ADR-002, PRD §5.8). It returns a
  /// superset of the features that could be in range, so results never change;
  /// only the number of exact distance computations drops. Disable it only to
  /// obtain a brute-force reference for the §18 benchmark test.
  final SpatialIndex<Zone>? _index;

  /// Exact distance computations performed since construction. Instrumentation
  /// for the PRD §18 spatial-prefilter benchmark, not a decision input.
  int evaluations = 0;

  final Map<String, _FeatureAlertState> _states = <String, _FeatureAlertState>{};

  /// Largest range at which any feature is considered, including margins.
  double get triggerRangeM => horizonM + locationMarginM + geometryMarginM;

  /// Whether a feature may ever drive a live warning (PRD §5.5).
  ///
  /// A feature is eligible only when it is a restricted feature *and* the
  /// dataset declared an alert-eligible geometry role. A missing role is not
  /// eligible: the dataset must state it, and the app must never infer one.
  static bool isAlertEligible(Zone zone) {
    if (!zone.isRestricted) return false;
    final role = zone.role;
    return role != null && role.isAlertEligible;
  }

  /// Returns the warning to raise for this fix, or null when nothing new is
  /// due. Never raises a warning while cycling is permitted (PRD §11.4).
  AlertEvent? evaluate(AlertFix fix) {
    if (enabledBands.isEmpty) return null;
    if (!fix.quality.allowsWarning) return null;
    if (ZoneEngine.cyclingPermitted(fix.time)) return null;

    final triggerRange = triggerRangeM;

    // Candidates: the whole feature list, or the bounding-box prefilter grown
    // past the re-arm margin so features in the re-arm band are still seen.
    final candidates = _index?.queryRadiusMeters(
          fix.latitude,
          fix.longitude,
          triggerRange + rearmMarginM,
        ) ??
        zones;

    Zone? nearest;
    var nearestDistance = double.infinity;
    var nearestInside = false;
    for (final zone in candidates) {
      if (!isAlertEligible(zone)) continue;
      final distance =
          ZoneEngine.distanceToZoneMeters(fix.latitude, fix.longitude, zone);
      evaluations++;
      // A feature beyond the trigger range never warns. Once the rider is well
      // clear of it (range plus the re-arm margin), forget it so a later
      // approach can warn again (PRD §11.3).
      if (distance > triggerRange) {
        if (distance > triggerRange + rearmMarginM) {
          _states.remove(zone.id);
        }
        continue;
      }
      if (distance < nearestDistance) {
        nearest = zone;
        nearestDistance = distance;
        nearestInside =
            zone.geometry.contains(GeoPosition(fix.longitude, fix.latitude));
      }
    }

    if (_index != null) {
      // A feature the prefilter did not return is provably outside
      // range + re-arm (the prefilter is a superset), so its history can be
      // forgotten safely. This makes the indexed path prune exactly the same
      // set as the brute-force path above.
      final live = <String>{for (final zone in candidates) zone.id};
      _states.removeWhere((id, _) => !live.contains(id));
    }

    if (nearest == null) return null;

    final band = AlertBand.forDistance(nearestDistance);
    final locationUncertain = fix.quality == FixQuality.unreliable;
    // An unreliable fix only justifies a warning when the feature is very
    // close; otherwise the position is too vague to be useful (PRD §8.3).
    if (locationUncertain &&
        nearestDistance > AlertBand.immediate + locationMarginM) {
      return null;
    }

    final stage = _stageFor(
      band: band,
      inside: nearestInside,
      uncertain: locationUncertain,
    );

    // A band whose stage is switched off does not notify, except for entry into
    // the feature itself.
    if (!nearestInside && !enabledBands.contains(band)) return null;

    final state = _states.putIfAbsent(nearest.id, _FeatureAlertState.new);
    final escalated = stage.severity > state.stage.severity;
    final cooldownElapsed = state.notifiedAt == null ||
        fix.time.difference(state.notifiedAt!) >= cooldown;
    final repeat =
        stage.severity == state.stage.severity && cooldownElapsed;
    if (!escalated && !repeat) return null;

    state.stage = stage;
    state.notifiedAt = fix.time;

    // Only a validated road match may claim a direction; the MVP has none, so
    // this is always false regardless of what the caller supplied.
    final directionTrusted = routeMatchingAvailable && fix.directionTrusted;

    final message = buildZoneAlertMessage(
      zoneName: nearest.name,
      distanceMeters: nearestDistance,
      bandMeters: band,
      directionTrusted: directionTrusted,
      locationUncertain: locationUncertain,
      precise: fix.quality.allowsPreciseDistance,
    );

    return AlertEvent(
      featureId: nearest.id,
      featureName: nearest.name,
      stage: stage,
      distanceM: nearestDistance,
      band: band,
      quality: fix.quality,
      directionTrusted: directionTrusted,
      message: message,
      dedupeKey: '$packVersion|${nearest.id}|${stage.wireName}',
    );
  }

  AlertStage _stageFor({
    required double band,
    required bool inside,
    required bool uncertain,
  }) {
    if (inside) return AlertStage.possibleEntry;
    if (uncertain) return AlertStage.uncertain;
    if (band <= AlertBand.immediate) return AlertStage.immediateWarningSent;
    if (band <= AlertBand.approach) return AlertStage.approachWarningSent;
    return AlertStage.earlyNoticeSent;
  }

  /// The current stage for a feature, or [AlertStage.clear] if none.
  AlertStage stageFor(String featureId) =>
      _states[featureId]?.stage ?? AlertStage.clear;

  /// Clears all history, e.g. when monitoring restarts.
  void reset() => _states.clear();

  /// Clears one feature's history.
  void resetFeature(String featureId) => _states.remove(featureId);
}
