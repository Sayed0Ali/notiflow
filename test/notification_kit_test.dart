import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/notification_kit.dart';

void main() {
  test('instance is a single shared object', () {
    expect(NotificationKit.instance, same(NotificationKit.instance));
  });
}
