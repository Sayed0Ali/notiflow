import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/notification_kit.dart';
import 'package:notification_kit/src/display/seen_messages.dart';
import 'package:notification_kit/src/routing/pending_tap_queue.dart';

import '../support/memory_key_value_store.dart';

NotificationTap _tap(String id, {TapSource source = TapSource.pushLaunch}) =>
    NotificationTap(
      payload: NotificationPayload(id: id, type: 't'),
      source: source,
    );

void main() {
  late List<String> delivered;
  late List<String> dropped;
  late Map<String, Object> storage;
  late PendingTapQueue queue;

  PendingTapQueue newQueue() => PendingTapQueue(
    deliver: (tap) async => delivered.add(tap.payload.id),
    routed: SeenMessages(MemoryKeyValueStore(storage), storageKey: 'r'),
    onDropped: (tap, reason) => dropped.add('${tap.payload.id}: $reason'),
  );

  setUp(() {
    delivered = [];
    dropped = [];
    storage = {};
    queue = newQueue();
  });

  test('a cold-start tap waits for the gate, then routes once', () async {
    await queue.add(_tap('a'));
    expect(delivered, isEmpty);
    expect(queue.pending?.payload.id, 'a');

    await queue.setReady(ready: true);
    await queue.setReady(ready: true);
    expect(delivered, ['a']);
    expect(queue.pending, isNull);
  });

  test('a tap while open is delivered at once', () async {
    await queue.setReady(ready: true);
    await queue.add(_tap('a', source: TapSource.pushOpened));
    expect(delivered, ['a']);
  });

  test('closing the gate (App Lock) holds taps until it reopens', () async {
    await queue.setReady(ready: true);
    await queue.setReady(ready: false);
    await queue.add(_tap('locked'));
    expect(delivered, isEmpty);
    await queue.setReady(ready: true);
    expect(delivered, ['locked']);
  });

  test('two taps before ready: the latest wins', () async {
    await queue.add(_tap('first'));
    await queue.add(_tap('second'));
    await queue.setReady(ready: true);
    expect(delivered, ['second']);
    expect(dropped.single, startsWith('first'));
  });

  test(
    'a push routed before is not routed again, even after restart',
    () async {
      await queue.setReady(ready: true);
      await queue.add(_tap('a'));
      final restarted = newQueue();
      await restarted.setReady(ready: true);
      await restarted.add(_tap('a'));
      expect(delivered, ['a']);
      expect(dropped.single, contains('already routed'));
    },
  );

  test('local taps can repeat (daily reminders)', () async {
    await queue.setReady(ready: true);
    await queue.add(_tap('reminder.x', source: TapSource.local));
    await queue.add(_tap('reminder.x', source: TapSource.local));
    expect(delivered, ['reminder.x', 'reminder.x']);
  });

  test('a button tap and the plain tap are separate', () async {
    await queue.setReady(ready: true);
    await queue.add(_tap('a'));
    await queue.add(
      const NotificationTap(
        payload: NotificationPayload(id: 'a', type: 't'),
        source: TapSource.pushOpened,
        actionId: 'done',
      ),
    );
    expect(delivered, ['a', 'a']);
  });
}
