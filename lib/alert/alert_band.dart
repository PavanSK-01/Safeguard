/// Distance bands used for warnings. Ordered from earliest to closest.
///
/// These are product defaults, not guaranteed stopping distances (PRD §11.1).
class AlertBand {
  const AlertBand._();

  static const double immediate = 50;
  static const double approach = 200;
  static const double early = 500;

  /// User-selectable warning distances, in metres.
  static const List<double> presets = <double>[early, approach, immediate];

  /// Band for a measured distance, honouring the configured horizon.
  static double forDistance(double distanceM) {
    if (distanceM <= immediate) return immediate;
    if (distanceM <= approach) return approach;
    return early;
  }

  /// Human label. Never relies on colour alone in the UI.
  static String label(double band) {
    if (band <= immediate) return 'IMMEDIATE WARNING';
    if (band <= approach) return 'APPROACH WARNING';
    return 'EARLY WARNING';
  }

  /// Human label for the configured warning distance.
  static String presetLabel(double preset) => '${preset.round()} m';
}
