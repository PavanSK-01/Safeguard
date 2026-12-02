import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';

import '../alert/alert_event.dart';

/// Owns every platform side effect used to deliver a warning:
/// notification banners, vibration and (optional) spoken warnings.
///
/// Every call is defensive: a missing or restricted platform capability must
/// never break the monitoring lifecycle.
class NotificationService {
  NotificationService({
    FlutterLocalNotificationsPlugin? notifications,
    FlutterTts? tts,
  })  : _notifications = notifications ?? FlutterLocalNotificationsPlugin(),
        _tts = tts ?? FlutterTts();

  static const String channelId = 'rider_guard_alerts';
  static const String channelName = 'Rider Guard warnings';
  static const String channelDescription =
      'Pedestrian-zone safety warnings for delivery riders';

  final FlutterLocalNotificationsPlugin _notifications;
  final FlutterTts _tts;

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _notifications.initialize(
        const InitializationSettings(android: android, iOS: darwin),
        onDidReceiveNotificationResponse: (_) {},
      );
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      // Text-to-speech unavailable; spoken warnings stay silent.
    }
  }

  /// Requests notification permissions. Returns true if granted or unknown.
  Future<bool> requestPermissions() async {
    var granted = true;
    try {
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final result = await android.requestNotificationsPermission();
        if (result != null) granted = result;
      }
    } catch (_) {}
    try {
      final ios = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        final result = await ios.requestPermissions(
          alert: true,
          badge: false,
          sound: true,
        );
        if (result != null) granted = granted && result;
      }
    } catch (_) {}
    return granted;
  }

  /// Whether the operating system currently allows banners. Defaults to true
  /// when the platform cannot be queried.
  Future<bool> notificationsEnabled() async {
    try {
      final android = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return await android.areNotificationsEnabled() ?? true;
      }
    } catch (_) {}
    return true;
  }

  /// Presents a zone warning using the rider's preferences.
  Future<void> showZoneAlert(
    AlertEvent event, {
    required bool showBanner,
    required bool vibrate,
    required bool speak,
  }) async {
    if (showBanner) {
      await _showBanner(event);
    }
    if (vibrate) {
      await _vibrate();
    }
    if (speak) {
      await _speak(event.message.spoken);
    }
  }

  /// Deterministic 31-bit notification id for a de-duplication key, so distinct
  /// feature/stage warnings never overwrite unrelated alerts (PRD §11.3).
  static int notificationIdFor(String dedupeKey) {
    var hash = 0;
    for (final unit in dedupeKey.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash;
  }

  /// Removes a completed alert's notification by its de-duplication key.
  Future<void> clearZoneAlert(String dedupeKey) async {
    try {
      await _notifications.cancel(notificationIdFor(dedupeKey));
    } catch (_) {
      // Nothing to clear, or the platform could not be reached.
    }
  }

  Future<void> _showBanner(AlertEvent event) async {
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.alarm,
        playSound: true,
        enableVibration: true,
        onlyAlertOnce: true,
        styleInformation: BigTextStyleInformation(event.message.body),
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: false,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );
    try {
      await _notifications.show(
        notificationIdFor(event.dedupeKey),
        event.message.title,
        event.message.body,
        details,
      );
    } catch (_) {
      // Banner delivery failed (permission or platform restriction).
    }
  }

  Future<void> _vibrate() async {
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(duration: 400);
      }
    } catch (_) {}
  }

  Future<void> _speak(String text) async {
    try {
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @visibleForTesting
  bool get isInitialized => _initialized;
}
