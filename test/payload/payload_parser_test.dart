import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';
import 'package:notification_kit/src/payload/payload_parser.dart';

void main() {
  const parser = PayloadParser();

  group('PayloadParser', () {
    test('reads every schema key', () {
      final result = parser.parse({
        'v': '1',
        'id': 'm-1',
        'type': 'booking.updated',
        'route': 'sawaa://bookings/42',
        'params': '{"bookingId":"42","count":3}',
        'channel': 'sessions',
        'priority': 'high',
        'privacy': 'public',
        'title': 'Title',
        'body': 'Body',
        'image': 'https://cdn.example.com/a.jpg',
        'group': 'bookings',
        'collapse': 'booking-42',
        'expiresAt': '2026-12-01T10:00:00Z',
      });

      final payload = result.payload!;
      expect(result.warnings, isEmpty);
      expect(payload.version, 1);
      expect(payload.id, 'm-1');
      expect(payload.type, 'booking.updated');
      expect(payload.route, 'sawaa://bookings/42');
      expect(payload.params, {'bookingId': '42', 'count': '3'});
      expect(payload.channelId, 'sessions');
      expect(payload.priority, NotificationPriority.high);
      expect(payload.privacy, PrivacyLevel.public);
      expect(payload.title, 'Title');
      expect(payload.body, 'Body');
      expect(payload.imageUrl, 'https://cdn.example.com/a.jpg');
      expect(payload.group, 'bookings');
      expect(payload.collapseKey, 'booking-42');
      expect(payload.displayKey, 'booking-42');
      expect(payload.expiresAt, DateTime.utc(2026, 12, 1, 10));
    });

    test('an empty map is unusable but does not throw', () {
      final result = parser.parse({});
      expect(result.isValid, isFalse);
      expect(result.warnings, contains('missing id'));
    });

    test('falls back to the FCM message id', () {
      final result = parser.parse({'type': 'x'}, fallbackId: 'fcm-9');
      expect(result.payload!.id, 'fcm-9');
      expect(result.payload!.displayKey, 'fcm-9');
    });

    test('missing v and type are read as 1 and "unknown" with warnings', () {
      final result = parser.parse({'id': 'a'});
      expect(result.payload!.version, 1);
      expect(result.payload!.type, 'unknown');
      expect(result.warnings, hasLength(2));
    });

    test('a newer version is parsed best effort', () {
      final result = parser.parse({'v': '2', 'id': 'a', 'type': 't'});
      expect(result.payload!.version, 2);
      expect(result.warnings.single, contains('newer'));
    });

    test('bad values are dropped with warnings, the rest is kept', () {
      final result = parser.parse({
        'v': 'one',
        'id': 'a',
        'type': 't',
        'params': '{not json',
        'priority': 'urgent',
        'privacy': 'hidden',
        'image': 'http://insecure.example.com/a.jpg',
        'expiresAt': 'tomorrow',
      });
      final payload = result.payload!;
      expect(payload.version, 1);
      expect(payload.params, isEmpty);
      expect(payload.priority, isNull);
      expect(payload.privacy, isNull);
      expect(payload.imageUrl, isNull);
      expect(payload.expiresAt, isNull);
      expect(result.warnings, hasLength(6));
    });

    test('params that are not an object are ignored', () {
      final result = parser.parse({'id': 'a', 'type': 't', 'params': '[1]'});
      expect(result.payload!.params, isEmpty);
      expect(result.warnings.last, contains('not an object'));
    });

    test('non-string values from local payloads are accepted', () {
      final result = parser.parse({
        'v': 1,
        'id': 7,
        'type': 't',
        'params': {'n': 1, 'ok': true, 'nested': <String, Object>{}},
      });
      expect(result.payload!.id, '7');
      expect(result.payload!.params, {'n': '1', 'ok': 'true'});
      expect(result.warnings.single, contains('params.nested'));
    });

    test('the notification block wins over data for display fields', () {
      final result = parser.parse(
        {'id': 'a', 'type': 't', 'title': 'data title', 'body': 'data body'},
        title: 'shown title',
        body: '  ',
        imageUrl: 'https://cdn.example.com/b.png',
      );
      expect(result.payload!.title, 'shown title');
      expect(result.payload!.body, 'data body');
      expect(result.payload!.imageUrl, 'https://cdn.example.com/b.png');
    });

    test('unknown keys are kept in extras', () {
      final result = parser.parse({'id': 'a', 'type': 't', 'campaign': 'c1'});
      expect(result.payload!.extras, {'campaign': 'c1'});
    });

    test('priority accepts the FCM spellings', () {
      NotificationPriority? read(String value) => parser
          .parse({'id': 'a', 'type': 't', 'priority': value})
          .payload!
          .priority;
      expect(read('default'), NotificationPriority.normal);
      expect(read('MAX'), NotificationPriority.high);
      expect(read('min'), NotificationPriority.low);
    });

    test('toData round-trips through the parser', () {
      final original = NotificationPayload(
        id: 'a',
        type: 'reminder.checkin',
        route: '/home',
        params: const {'k': 'v'},
        channelId: 'reminders',
        priority: NotificationPriority.low,
        privacy: PrivacyLevel.secret,
        title: 'T',
        body: 'B',
        imageUrl: 'https://cdn.example.com/c.webp',
        group: 'g',
        collapseKey: 'c',
        expiresAt: DateTime.utc(2027),
        extras: const {'x': 'y'},
      );
      final result = parser.parse(original.toData());
      expect(result.warnings, isEmpty);
      expect(result.payload!.toData(), original.toData());
    });

    test('expiry includes the expiry moment itself', () {
      final payload = NotificationPayload(
        id: 'a',
        type: 't',
        expiresAt: DateTime.utc(2026, 11, 21, 12),
      );
      expect(payload.isExpiredAt(DateTime.utc(2026, 11, 21, 11)), isFalse);
      expect(payload.isExpiredAt(DateTime.utc(2026, 11, 21, 12)), isTrue);
    });
  });
}
