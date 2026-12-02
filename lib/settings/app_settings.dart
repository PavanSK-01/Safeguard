import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../alert/alert_engine.dart';

/// Rider-facing preferences, persisted between shifts.
///
/// Defaults follow the product specification: vibration on, notification
/// banners on, spoken warnings off, and all three warning stages active.
class AppSettings extends ChangeNotifier {
  AppSettings({SharedPreferences? preferences}) : _preferences = preferences;

  static const String _kVibration = 'settings.vibration';
  static const String _kBanners = 'settings.banners';
  static const String _kVoice = 'settings.voice';
  static const String _kStageEarly = 'settings.stage.early';
  static const String _kStageApproach = 'settings.stage.approach';
  static const String _kStageImmediate = 'settings.stage.immediate';

  SharedPreferences? _preferences;

  bool _vibration = true;
  bool _banners = true;
  bool _voice = false;
  bool _stageEarly = true;
  bool _stageApproach = true;
  bool _stageImmediate = true;
  bool _loaded = false;

  bool get vibration => _vibration;
  bool get banners => _banners;
  bool get voice => _voice;
  bool get loaded => _loaded;

  /// The three warning stages the rider may enable, closest stage last.
  bool get stageEarly => _stageEarly;
  bool get stageApproach => _stageApproach;
  bool get stageImmediate => _stageImmediate;

  /// The stages that are currently active, as warning distances in metres.
  ///
  /// All three stages can run at once: an enabled 500 m stage still warns when
  /// a rider is already only 100 m away, so a closer stage is never the price
  /// of a farther one.
  Set<double> get enabledBands => <double>{
        if (_stageEarly) AlertBand.early,
        if (_stageApproach) AlertBand.approach,
        if (_stageImmediate) AlertBand.immediate,
      };

  bool isStageEnabled(double band) => enabledBands.contains(band);

  Future<void> load() async {
    try {
      final prefs = _preferences ??= await SharedPreferences.getInstance();
      _vibration = prefs.getBool(_kVibration) ?? true;
      _banners = prefs.getBool(_kBanners) ?? true;
      _voice = prefs.getBool(_kVoice) ?? false;
      _stageEarly = prefs.getBool(_kStageEarly) ?? true;
      _stageApproach = prefs.getBool(_kStageApproach) ?? true;
      _stageImmediate = prefs.getBool(_kStageImmediate) ?? true;
    } catch (_) {
      // Preferences unavailable (e.g. tests) — keep documented defaults.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setVibration(bool value) =>
      _update(() => _vibration = value, _kVibration, value);

  Future<void> setBanners(bool value) =>
      _update(() => _banners = value, _kBanners, value);

  Future<void> setVoice(bool value) =>
      _update(() => _voice = value, _kVoice, value);

  Future<void> setStage(double band, bool value) {
    if (band == AlertBand.early) {
      return _update(() => _stageEarly = value, _kStageEarly, value);
    }
    if (band == AlertBand.approach) {
      return _update(() => _stageApproach = value, _kStageApproach, value);
    }
    if (band == AlertBand.immediate) {
      return _update(() => _stageImmediate = value, _kStageImmediate, value);
    }
    return Future<void>.value();
  }

  Future<void> _update(
    VoidCallback apply,
    String key,
    Object value,
  ) async {
    apply();
    notifyListeners();
    try {
      final prefs = _preferences ??= await SharedPreferences.getInstance();
      if (value is bool) {
        await prefs.setBool(key, value);
      }
    } catch (_) {
      // Persisting is best-effort; the in-memory value still applies.
    }
  }
}
