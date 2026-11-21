import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/src/display/local_id.dart';

void main() {
  test('is stable, positive and differs between keys', () {
    // FNV-1a of "a" is 0xe40c292c; the top bit is cleared.
    expect(localNotificationId('a'), 0xe40c292c & 0x7fffffff);
    expect(localNotificationId('b-42'), localNotificationId('b-42'));
    expect(localNotificationId('x'), isNot(localNotificationId('y')));
    expect(localNotificationId('تذكير'), greaterThanOrEqualTo(0));
  });
}
