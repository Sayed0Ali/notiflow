import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/display/conversation_store.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/display/local_id.dart';
import 'package:notiflow/src/display/message_pipeline.dart';
import 'package:notiflow/src/display/seen_messages.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';
import 'package:notiflow/src/storage_keys.dart';

import '../support/fakes.dart';

NotificationConfig chatConfig() => NotificationConfig(
  channels: const [
    KitChannel(
      id: 'chat',
      name: 'Chat',
      importance: KitImportance.high,
      sound: 'ding',
      iosSound: 'ding.caf',
      timeSensitive: true,
    ),
  ],
  defaultChannelId: 'chat',
  stylesByType: const {'chat': KitStyle.messaging},
  actionsByType: const {
    'chat': [KitAction.reply(id: 'reply', title: 'Reply', placeholder: 'Aa')],
  },
  privacy: const PrivacyDefaults(
    genericTitle: {'en': 'App'},
    genericBody: {'en': 'New message'},
  ),
  selfName: 'Me',
);

Map<String, Object?> chatData(String id, {String conversation = 'c1'}) => {
  'v': '1',
  'id': id,
  'type': 'chat.message',
  'sender': 'Mona',
  'conversation': conversation,
  'conversationTitle': 'Team',
  'privacy': 'public',
};

void main() {
  const parser = PayloadParser();

  test('the parser reads chat keys and writes them back', () {
    final payload = parser.parse(chatData('m1')).payload!;
    expect(payload.sender, 'Mona');
    expect(payload.conversation, 'c1');
    expect(payload.conversationTitle, 'Team');
    expect(payload.extras, isEmpty);
    expect(parser.parse(payload.toData()).payload!.conversation, 'c1');
  });

  test('config JSON keeps styles, sounds and reply buttons', () {
    final config = NotificationConfig.fromJson(
      jsonDecode(jsonEncode(chatConfig().toJson())) as Map<String, Object?>,
    );
    expect(config.styleFor('chat.message'), KitStyle.messaging);
    expect(config.styleFor('news'), KitStyle.auto);
    expect(config.selfName, 'Me');
    final channel = config.channels.single;
    expect(channel.sound, 'ding');
    expect(channel.iosSound, 'ding.caf');
    expect(channel.timeSensitive, isTrue);
    final reply = config.actionsFor('chat.message').single;
    expect(reply.reply, isTrue);
    expect(reply.placeholder, 'Aa');
  });

  group('DisplayDecider', () {
    ShowNotification decide(
      Map<String, Object?> data, {
      bool discreet = false,
    }) =>
        DisplayDecider(chatConfig()).decide(
              const PayloadParser().parse({
                ...data,
                'body': 'hi',
                'title': 'Mona',
              }).payload!,
              inForeground: false,
              shownBySystem: false,
              isNew: true,
              discreet: discreet,
              now: DateTime.utc(2026),
              locale: 'en',
            )
            as ShowNotification;

    test('a chat message is one notification per conversation', () {
      final first = decide(chatData('m1'));
      final second = decide(chatData('m2'));
      expect(first.style, KitStyle.messaging);
      expect(first.localId, localNotificationId('conv:c1'));
      expect(second.localId, first.localId);
    });

    test('discreet mode hides the chat behind generic text', () {
      final decision = decide({
        ...chatData('m1'),
        'privacy': 'private',
      }, discreet: true);
      expect(decision.style, KitStyle.auto);
      expect(decision.body, 'New message');
    });

    test('without a conversation it is a plain notification', () {
      final decision = decide({...chatData('m1')}..remove('conversation'));
      expect(decision.style, KitStyle.auto);
    });
  });

  test('ConversationStore keeps the latest lines and forgets', () async {
    final store = ConversationStore(MemoryKeyValueStore(), capacity: 3);
    for (var i = 0; i < 5; i++) {
      await store.add(
        'c1',
        ConversationMessage(text: 't$i', at: DateTime.utc(2026, 1, 1, 0, i)),
      );
    }
    expect((await store.read('c1')).map((l) => l.text), ['t2', 't3', 't4']);
    await store.clear('c1');
    expect(await store.read('c1'), isEmpty);
  });

  test('the pipeline redraws a conversation with its earlier lines', () async {
    final local = FakeLocal();
    final pipeline = MessagePipeline(
      decider: DisplayDecider(chatConfig()),
      seen: SeenMessages(MemoryKeyValueStore(), storageKey: 's'),
      conversations: ConversationStore(MemoryKeyValueStore()),
      local: local,
      observer: RecordingObserver(),
      now: () => DateTime.utc(2026, 11, 21),
    );
    for (final (id, text) in [('m1', 'Hi'), ('m2', 'Are you there?')]) {
      await pipeline.handle(
        KitRemoteMessage(data: chatData(id), title: 'Mona', body: text),
        inForeground: false,
        discreet: false,
        locale: 'en',
      );
    }
    expect(local.shown, hasLength(2));
    expect(local.shown.last.conversation.map((l) => l.text), [
      'Hi',
      'Are you there?',
    ]);
    expect(local.shown.last.conversation.last.sender, 'Mona');
    expect(local.shown.last.localId, local.shown.first.localId);
  });

  group('after a reply', () {
    late FakeLocal local;
    late MemoryKeyValueStore store;

    setUp(() async {
      local = FakeLocal();
      store = MemoryKeyValueStore();
      await BackgroundSettings(
        config: chatConfig(),
        locale: 'en',
        discreet: false,
      ).write(store);
      await ConversationStore(store).add(
        'c1',
        ConversationMessage(text: 'Hi', at: DateTime.utc(2026), sender: 'Mona'),
      );
    });

    test('a conversation is redrawn quietly with the reply last', () async {
      await redrawAfterReply(
        store,
        local,
        payload: jsonEncode({...chatData('m1'), 'title': 'Mona', 'body': 'Hi'}),
        input: 'On my way',
      );
      final shown = local.shown.single;
      expect(shown.quiet, isTrue);
      expect(shown.localId, localNotificationId('conv:c1'));
      expect(shown.conversation.map((l) => l.text), ['Hi', 'On my way']);
      expect(shown.conversation.last.sender, isNull);
    });

    test('any other notification is removed', () async {
      final plain = {...chatData('m2')}..remove('conversation');
      await redrawAfterReply(
        store,
        local,
        payload: jsonEncode(plain),
        input: 'ok',
      );
      expect(local.shown, isEmpty);
      expect(local.cancelled, [localNotificationId('m2')]);
    });
  });

  group('background actions', () {
    late MemoryKeyValueStore store;
    final payload = jsonEncode(chatData('m1'));

    setUp(() => store = MemoryKeyValueStore());

    Future<void> run({
      NotiflowBackgroundHandler? handler,
      bool saved = true,
    }) async {
      if (saved) await store.setString(StorageKeys.backgroundHandler, '42');
      await handleBackgroundAction(
        store,
        payload: payload,
        actionId: 'reply',
        input: 'On my way',
        resolve: (raw) => raw == 42 ? handler : null,
      );
    }

    test('a saved handler gets the reply now; nothing is stored', () async {
      final got = <NotificationTap>[];
      await run(handler: (tap) async => got.add(tap));
      expect(got.single.input, 'On my way');
      expect(got.single.actionId, 'reply');
      expect(got.single.payload.conversation, 'c1');
      expect(got.single.source, TapSource.backgroundAction);
      expect(await store.getStringList(StorageKeys.backgroundActions), isNull);
    });

    test('without a handler, or when it throws, the action is kept', () async {
      await run(saved: false);
      await run(handler: (_) => Future.error(StateError('offline')));
      final kept = await store.getStringList(StorageKeys.backgroundActions);
      expect(kept, hasLength(2));
      expect(
        (jsonDecode(kept!.last) as Map<String, Object?>)['input'],
        'On my way',
      );
    });
  });
}
