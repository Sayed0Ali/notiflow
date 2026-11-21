import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/src/display/seen_messages.dart';

import '../support/memory_key_value_store.dart';

void main() {
  group('SeenMessages', () {
    test('accepts an id once', () async {
      final seen = SeenMessages(MemoryKeyValueStore(), storageKey: 'seen');
      expect(await seen.markIfNew('a'), isTrue);
      expect(await seen.markIfNew('a'), isFalse);
      expect(await seen.contains('a'), isTrue);
      expect(await seen.contains('b'), isFalse);
    });

    test('is shared through storage, like two isolates', () async {
      final shared = <String, Object>{};
      final app = SeenMessages(MemoryKeyValueStore(shared), storageKey: 's');
      final background = SeenMessages(
        MemoryKeyValueStore(shared),
        storageKey: 's',
      );
      expect(await background.markIfNew('m'), isTrue);
      expect(await app.markIfNew('m'), isFalse);
    });

    test('forgets the oldest ids past capacity', () async {
      final seen = SeenMessages(
        MemoryKeyValueStore(),
        storageKey: 's',
        capacity: 2,
      );
      await seen.markIfNew('a');
      await seen.markIfNew('b');
      await seen.markIfNew('c');
      expect(await seen.contains('a'), isFalse);
      expect(await seen.contains('b'), isTrue);
      expect(await seen.contains('c'), isTrue);
    });

    test('concurrent calls for the same id accept it once', () async {
      final seen = SeenMessages(MemoryKeyValueStore(), storageKey: 's');
      final results = await Future.wait([
        seen.markIfNew('x'),
        seen.markIfNew('x'),
        seen.markIfNew('x'),
      ]);
      expect(results.where((isNew) => isNew), hasLength(1));
    });
  });
}
