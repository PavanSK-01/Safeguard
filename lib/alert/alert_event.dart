import 'alert_messages.dart';
import 'alert_stage.dart';

/// A single warning the engine has decided is due for one feature.
///
/// Carries everything the delivery layer and the UI need, without GPS or
/// platform types, so it can be asserted in headless tests.
class AlertEvent {
  const AlertEvent({
    required this.featureId,
    required this.featureName,
    required this.stage,
    required this.distanceM,
    required this.band,
    required this.quality,
    required this.directionTrusted,
    required this.message,
    required this.dedupeKey,
  });

  final String featureId;
  final String featureName;
  final AlertStage stage;

  /// Measured geometric distance to the feature, in metres.
  final double distanceM;

  /// The warning band the feature falls into (50 / 200 / 500 m).
  final double band;

  /// Quality of the fix the decision was based on.
  final FixQuality quality;

  /// Whether the approach direction is trustworthy enough to say "ahead"
  /// (PRD §8.5, §11.2). False in the MVP proximity model.
  final bool directionTrusted;

  /// The rider-facing wording for this event.
  final ZoneAlertMessage message;

  /// Deterministic key for de-duplication: monitoring session is scoped by the
  /// engine instance, and this combines the regional pack version, the feature
  /// ID and the alert stage (PRD §11.3).
  final String dedupeKey;
}
