import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/notification_kit.dart';
import 'package:notification_kit/src/display/display_decider.dart';
import 'package:notification_kit/src/display/message_pipeline.dart';
import 'package:notification_kit/src/display/seen_messages.dart';
import 'package:notification_kit/src/platform/messaging_gateway.dart';

import '../support/fakes.dart';
import '../support/memory_key_value_store.dart';

void main() {
  late FakeLocal local;
  late RecordingObserver observer;
  late MessagePipeline pipeline;

  setUp(() {
    local = FakeLocal();
    observer = RecordingObserver();
    pipeline = MessagePipeline(
      decider: DisplayDecider(testConfig()),
      seen: SeenMessages(MemoryKeyValueStore(), storageKey: 's'),
      local: local,
      observer: observer,
      now: () => DateTime.utc(2026, 11, 21),
    );
  });

  Future<DisplayDecision> handle(
    KitRemoteMessage message, {
    bool inForeground = true,
  }) => pipeline.handle(
    message,
    inForeground: inForeground,
    discreet: false,
    locale: 'en',
  );

  test('shows a foreground message and stores its payload', () async {
    final decision = await handle(
      const KitRemoteMessage(
        messageId: 'fcm-1',
        data: {'v': '1', 'id': 'm1', 'type': 'reminder.checkin'},
        title: 'Check in',
        body: 'How are you?',
        hasNotification: true,
      ),
    );
    expect(decision, isA<ShowNotification>());
    final stored = jsonDecode(local.payloads.single) as Map<String, Object?>;
    expect(stored['id'], 'm1');
    expect(stored['title'], 'Check in');
    expect(observer.events.map((e) => e.kind), [
      NotificationEventKind.received,
      NotificationEventKind.displayed,
    ]);
  });

  test('the same message twice is shown once', () async {
    const message = KitRemoteMessage(
      data: {'id': 'm1', 'type': 'reminder', 'title': 'T'},
    );
    await handle(message);
    final second = await handle(message);
    expect((second as Drop).reason, DropReason.duplicate);
    expect(local.shown, hasLength(1));
  });

  test('a background notification message is left to the OS', () async {
    final decision = await handle(
      const KitRemoteMessage(
        data: {'id': 'm2', 'type': 'reminder'},
        title: 'T',
        hasNotification: true,
      ),
      inForeground: false,
    );
    expect(decision, isA<LeftToSystem>());
    expect(local.shown, isEmpty);
  });

  test('background data with text is displayed by the kit', () async {
    await handle(
      const KitRemoteMessage(
        data: {'id': 'm3', 'type': 'message.new', 'title': 'Hi', 'body': 'B'},
      ),
      inForeground: false,
    );
    expect(local.shown.single.title, 'Hi');
  });

  test('a message with no id at all is dropped as invalid', () async {
    final decision = await handle(const KitRemoteMessage(data: {}));
    expect((decision as Drop).reason, DropReason.invalid);
    expect(observer.events.single.dropReason, DropReason.invalid);
    expect(observer.logs.single, contains('missing id'));
  });
}
