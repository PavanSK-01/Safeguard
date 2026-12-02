import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/alert/alert_stage.dart';
import 'package:krefeld_rider_guard/services/location_filter.dart';

void main() {
  const filter = LocationFilter();
  final now = DateTime(2026, 11, 30, 12);

  group('LocationFilter — GPS accuracy and staleness gating', () {
    test('a fresh, accurate fix is usable', () {
      final quality = filter.check(accuracyMeters: 10, fixTime: now, now: now);
      expect(quality.usable, isTrue);
      expect(quality.reason, isNull);
    });

    test('a fix exactly at the accuracy limit is usable', () {
      final quality = filter.check(accuracyMeters: 80, fixTime: now, now: now);
      expect(quality.usable, isTrue);
    });

    test('a fix coarser than the limit is rejected with a reason', () {
      final quality = filter.check(accuracyMeters: 120, fixTime: now, now: now);
      expect(quality.usable, isFalse);
      expect(quality.reason, contains('accuracy'));
    });

    test('a non-positive accuracy is rejected', () {
      final quality = filter.check(accuracyMeters: 0, fixTime: now, now: now);
      expect(quality.usable, isFalse);
    });

    test('a fix exactly at the age limit is usable', () {
      final quality = filter.check(
        accuracyMeters: 10,
        fixTime: now.subtract(const Duration(seconds: 30)),
        now: now,
      );
      expect(quality.usable, isTrue);
    });

    test('a stale fix is rejected with a reason', () {
      final quality = filter.check(
        accuracyMeters: 10,
        fixTime: now.subtract(const Duration(minutes: 2)),
        now: now,
      );
      expect(quality.usable, isFalse);
      expect(quality.reason, contains('old'));
    });

    test('a custom filter honours tighter limits', () {
      const tight = LocationFilter(
        maxAccuracyMeters: 20,
        maxAge: Duration(seconds: 5),
      );
      expect(
        tight.check(accuracyMeters: 25, fixTime: now, now: now).usable,
        isFalse,
      );
      expect(
        tight
            .check(
              accuracyMeters: 10,
              fixTime: now.subtract(const Duration(seconds: 10)),
              now: now,
            )
            .usable,
        isFalse,
      );
    });
  });

  group('LocationFilter — FixQuality classification (PRD §8.3)', () {
    test('a non-positive accuracy is unavailable', () {
      expect(
        filter.classify(accuracyMeters: 0, fixTime: now, now: now),
        FixQuality.unavailable,
      );
    });

    test('a fix older than the age limit is stale', () {
      expect(
        filter.classify(
          accuracyMeters: 10,
          fixTime: now.subtract(const Duration(minutes: 2)),
          now: now,
        ),
        FixQuality.stale,
      );
    });

    test('accuracy maps to good / degraded / unreliable', () {
      expect(
        filter.classify(accuracyMeters: 10, fixTime: now, now: now),
        FixQuality.good,
      );
      expect(
        filter.classify(accuracyMeters: 25, fixTime: now, now: now),
        FixQuality.good,
      );
      expect(
        filter.classify(accuracyMeters: 40, fixTime: now, now: now),
        FixQuality.degraded,
      );
      expect(
        filter.classify(accuracyMeters: 50, fixTime: now, now: now),
        FixQuality.degraded,
      );
      expect(
        filter.classify(accuracyMeters: 70, fixTime: now, now: now),
        FixQuality.unreliable,
      );
    });
  });
}
