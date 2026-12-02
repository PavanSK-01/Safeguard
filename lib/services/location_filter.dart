import '../alert/alert_stage.dart';

/// Outcome of a GPS-quality check.
class LocationQuality {
  const LocationQuality({required this.usable, this.reason});

  final bool usable;

  /// Human-readable explanation when [usable] is false.
  final String? reason;
}

/// Rejects GPS fixes that are too imprecise or too old to drive a warning.
///
/// Uses primitives only so it can be unit tested without the geolocator plugin.
class LocationFilter {
  const LocationFilter({
    this.maxAccuracyMeters = 80,
    this.maxAge = const Duration(seconds: 30),
    this.goodAccuracyMeters = 25,
    this.degradedAccuracyMeters = 50,
  });

  /// Largest horizontal accuracy tolerated, in metres.
  final double maxAccuracyMeters;

  /// Oldest acceptable fix age.
  final Duration maxAge;

  /// Accuracy at or below which a fix is [FixQuality.good].
  final double goodAccuracyMeters;

  /// Accuracy at or below which a fix is [FixQuality.degraded].
  final double degradedAccuracyMeters;

  LocationQuality check({
    required double accuracyMeters,
    required DateTime fixTime,
    required DateTime now,
  }) {
    if (accuracyMeters <= 0 || accuracyMeters > maxAccuracyMeters) {
      return LocationQuality(
        usable: false,
        reason: 'GPS accuracy ±${accuracyMeters.round()} m exceeds the '
            '±${maxAccuracyMeters.round()} m limit.',
      );
    }
    final age = now.difference(fixTime);
    if (age > maxAge) {
      return LocationQuality(
        usable: false,
        reason: 'Last GPS fix is ${age.inSeconds} s old.',
      );
    }
    return const LocationQuality(usable: true);
  }

  /// App-level quality category for a fix (PRD §8.3).
  ///
  /// These thresholds are engineering values, not statistical guarantees:
  /// Android and iOS report accuracy with different meanings.
  FixQuality classify({
    required double accuracyMeters,
    required DateTime fixTime,
    required DateTime now,
  }) {
    if (accuracyMeters <= 0) return FixQuality.unavailable;
    if (now.difference(fixTime) > maxAge) return FixQuality.stale;
    if (accuracyMeters <= goodAccuracyMeters) return FixQuality.good;
    if (accuracyMeters <= degradedAccuracyMeters) return FixQuality.degraded;
    return FixQuality.unreliable;
  }
}
