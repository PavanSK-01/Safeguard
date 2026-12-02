import 'alert_band.dart';

/// The exact text rendered into an operating-system notification and, when
/// enabled, spoken aloud. Kept pure so it can be asserted in unit tests.
class ZoneAlertMessage {
  const ZoneAlertMessage({
    required this.title,
    required this.body,
    required this.spoken,
    required this.bandLabel,
  });

  final String title;
  final String body;
  final String spoken;
  final String bandLabel;
}

/// Builds the rider-facing warning for a proximity event (PRD §11.2).
///
/// Three wordings are possible, and the choice is driven by what the app
/// actually knows:
///
/// * [directionTrusted] — the app has a reliable direction, so it may say
///   "ahead" and describe the distance along the route.
/// * [locationUncertain] — the position cannot be trusted, so it uses the
///   location-uncertain wording and states no distance or feature name.
/// * otherwise (the MVP default) — geometric proximity only, so it says the
///   feature is nearby and states the distance *from the mapped boundary* with
///   an explicit note that direction is uncertain (PRD §8.5).
///
/// The wording never claims the rider is safe and never says "ahead" without a
/// trustworthy direction.
ZoneAlertMessage buildZoneAlertMessage({
  required String zoneName,
  required double distanceMeters,
  required double bandMeters,
  required bool directionTrusted,
  required bool locationUncertain,
  required bool precise,
}) {
  final bandLabel = AlertBand.label(bandMeters);

  if (locationUncertain) {
    return ZoneAlertMessage(
      title: 'LOCATION UNCERTAIN',
      body: 'A known restricted zone may be nearby.\n'
          'Rider Guard cannot confirm your exact position.\n'
          'Check your surroundings and local signs.',
      spoken: 'Location uncertain. A known restricted zone may be nearby. '
          'Rider Guard cannot confirm your exact position. '
          'Check your surroundings and local signs.',
      bandLabel: bandLabel,
    );
  }

  final metres = _roundedDistance(distanceMeters, precise: precise);

  if (directionTrusted) {
    return ZoneAlertMessage(
      title: 'PEDESTRIAN ZONE AHEAD',
      body: '$zoneName\n'
          'Approximately $metres m along your matched route.\n'
          'Cycling is currently prohibited.\n'
          'Please choose a permitted alternative.',
      spoken: 'Pedestrian zone ahead. $zoneName, approximately $metres metres '
          'along your route. Cycling is currently prohibited. '
          'Please choose a permitted alternative.',
      bandLabel: bandLabel,
    );
  }

  return ZoneAlertMessage(
    title: 'RESTRICTED ZONE NEARBY',
    body: '$zoneName\n'
        'Approximately $metres m from the mapped boundary.\n'
        'Direction is uncertain.\n'
        'Check your route and local signs.',
    spoken: 'Restricted zone nearby. $zoneName, approximately $metres metres '
        'from the mapped boundary. Direction is uncertain. '
        'Check your route and local signs.',
    bandLabel: bandLabel,
  );
}

/// The wording shown when the installed regional data needs review, so the app
/// never implies it holds a complete restriction list (PRD §11.2, §19).
ZoneAlertMessage limitedDataMessage() => const ZoneAlertMessage(
      title: 'REGIONAL DATA LIMITED',
      body: 'The installed restriction data needs review.\n'
          'Do not rely on Rider Guard as a complete restriction list.',
      spoken: 'Regional data limited. The installed restriction data needs '
          'review. Do not rely on Rider Guard as a complete restriction list.',
      bandLabel: 'DATA LIMITED',
    );

/// Rounds a distance for display: tens of metres when the fix is precise,
/// fifties when it is only coarse. Never shows false metre-level precision.
int _roundedDistance(double metres, {required bool precise}) {
  final step = precise ? 10 : 50;
  return ((metres / step).round() * step).clamp(step, 1 << 20);
}
