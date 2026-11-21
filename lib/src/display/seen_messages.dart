import 'package:notification_kit/src/platform/key_value_store.dart';

/// Remembers the most recent message ids, so the same message is never
/// handled twice: not when FCM redelivers it, not when both the
/// background isolate and the app see it, not after a hot restart.
///
/// Calls from one isolate run one at a time. Two isolates can still race
/// in theory; displayed notifications are keyed by message id as well,
/// so a lost race replaces a notification instead of doubling it.
class SeenMessages {
  /// Creates a store of at most [capacity] ids under [storageKey].
  SeenMessages(this._store, {required this.storageKey, this.capacity = 200})
    : assert(capacity > 0, 'capacity must be positive');

  final KeyValueStore _store;

  /// Where the ids are kept.
  final String storageKey;

  /// How many ids are kept; the oldest are forgotten first.
  final int capacity;

  Future<void> _tail = Future<void>.value();

  /// Records [id] and returns true, or returns false when it was already
  /// recorded.
  Future<bool> markIfNew(String id) => _serialized(() async {
    final ids = await _read();
    if (ids.contains(id)) return false;
    final next = [...ids, id];
    final kept = next.length > capacity
        ? next.sublist(next.length - capacity)
        : next;
    await _store.setStringList(storageKey, kept);
    return true;
  });

  /// Whether [id] was recorded.
  Future<bool> contains(String id) =>
      _serialized(() async => (await _read()).contains(id));

  Future<List<String>> _read() async {
    await _store.reload();
    return await _store.getStringList(storageKey) ?? const [];
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
