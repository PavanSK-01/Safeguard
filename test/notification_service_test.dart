import 'package:flutter_test/flutter_test.dart';
import 'package:krefeld_rider_guard/services/notification_service.dart';

void main() {
  group('NotificationService.notificationIdFor (PRD §11.3)', () {
    test('is deterministic for the same key', () {
      const key = 'DE-NW-KR@1.0.0|zone-1|EARLY_NOTICE_SENT';
      expect(
        NotificationService.notificationIdFor(key),
        NotificationService.notificationIdFor(key),
      );
    });

    test('distinct keys yield distinct ids', () {
      final ids = <int>{
        NotificationService.notificationIdFor('p|a|EARLY_NOTICE_SENT'),
        NotificationService.notificationIdFor('p|a|APPROACH_WARNING_SENT'),
        NotificationService.notificationIdFor('p|b|EARLY_NOTICE_SENT'),
        NotificationService.notificationIdFor('p|b|APPROACH_WARNING_SENT'),
      };
      expect(ids.length, 4);
    });

    test('the id is a non-negative 31-bit integer', () {
      for (final key in <String>['', 'a', 'a very long de-duplication key']) {
        final id = NotificationService.notificationIdFor(key);
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x7fffffff));
      }
    });
  });
}
