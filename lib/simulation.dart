import 'models/zone.dart';

/// Synthetic test fixture for the desk simulation.
///
/// The coordinates below are INVENTED for demonstration and do NOT represent
/// any real Krefeld street, square or legal pedestrian zone. This fixture is
/// deliberately kept out of `assets/krefeld_zones.geojson` so the production
/// dataset is never contaminated with fabricated geometry.
const String simulationDisclaimer =
    'SIMULATED route and zones — invented coordinates, not real streets. For testing the alert engine only.';

/// Two synthetic restricted zones placed across the simulated route:
/// a pedestrian street (line) and a market square (polygon).
List<Zone> demoZones() => [
  Zone.fromFeature({
    // A verified corridor role is required before the alert engine will warn
    // (PRD §5.5); a feature with no declared role is never alert-eligible.
    'properties': {
      'id': 'sim-line',
      'name': 'SIMULATED — pedestrian street',
      'type': 'restricted',
      'geometry_role': 'legal_corridor',
      'length_m': 133,
    },
    'geometry': {
      'type': 'LineString',
      'coordinates': [
        [6.56350, 51.33240],
        [6.56350, 51.33360],
      ],
    },
  }),
  Zone.fromFeature({
    'properties': {
      'id': 'sim-plaza',
      'name': 'SIMULATED — market square',
      'type': 'restricted',
      'geometry_role': 'legal_area',
    },
    'geometry': {
      'type': 'Polygon',
      'coordinates': [
        [
          [6.56650, 51.33260],
          [6.56750, 51.33260],
          [6.56750, 51.33340],
          [6.56650, 51.33340],
          [6.56650, 51.33260],
        ],
      ],
    },
  }),
];

/// Waypoints of a simulated eastbound ride, as (latitude, longitude).
const List<List<double>> simWaypoints = [
  [51.33300, 6.56000],
  [51.33300, 6.57200],
];

/// Interpolate [simWaypoints] into a smooth list of (latitude, longitude) fixes.
List<List<double>> buildSimRoute({int steps = 120}) {
  final segs = simWaypoints.length - 1;
  if (segs < 1) return [simWaypoints.first];
  final perSeg = (steps / segs).round().clamp(1, steps);
  final pts = <List<double>>[];
  for (var s = 0; s < segs; s++) {
    final a = simWaypoints[s], b = simWaypoints[s + 1];
    for (var i = 0; i < perSeg; i++) {
      final t = i / perSeg;
      pts.add([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
    }
  }
  pts.add(simWaypoints.last);
  return pts;
}
