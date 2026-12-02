import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/alert/alert_engine.dart';
import 'package:krefeld_rider_guard/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('warning stages can be enabled independently', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settings = AppSettings();
    await settings.load();

    expect(settings.stageEarly, isTrue);
    expect(settings.stageApproach, isTrue);
    expect(settings.stageImmediate, isTrue);
    expect(
      settings.enabledBands,
      <double>{AlertBand.early, AlertBand.approach, AlertBand.immediate},
    );

    // Turning the farthest stage off must not touch the closer ones.
    await settings.setStage(AlertBand.early, false);
    expect(settings.stageEarly, isFalse);
    expect(settings.stageApproach, isTrue);
    expect(settings.stageImmediate, isTrue);
    expect(
      settings.enabledBands,
      <double>{AlertBand.approach, AlertBand.immediate},
    );
  });

  test('alert preferences persist and reload', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final first = AppSettings();
    await first.load();
    await first.setVoice(true);
    await first.setVibration(false);
    await first.setStage(AlertBand.immediate, false);

    final second = AppSettings();
    await second.load();
    expect(second.voice, isTrue);
    expect(second.vibration, isFalse);
    expect(second.stageImmediate, isFalse);
    expect(second.stageEarly, isTrue);
  });
}
