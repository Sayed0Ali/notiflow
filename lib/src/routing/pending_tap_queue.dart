import 'package:notification_kit/src/display/seen_messages.dart';
import 'package:notification_kit/src/routing/notification_tap.dart';

/// Holds the latest tap until the app is ready, then delivers it once.
///
/// One slot, latest wins: two taps before the app is ready mean the user
/// wants the second. The gate starts closed.
class PendingTapQueue {
  /// Creates the queue.
  PendingTapQueue({
    required this.deliver,
    required this._routed,
    this.onDropped,
  });

  /// Delivers a tap to the app's router.
  final Future<void> Function(NotificationTap tap) deliver;

  /// Told about taps that are not delivered, and why.
  final void Function(NotificationTap tap, String reason)? onDropped;

  final SeenMessages _routed;
  bool _ready = false;
  NotificationTap? _pending;
  Future<void> _tail = Future<void>.value();

  /// Whether the gate is open.
  bool get isReady => _ready;

  /// The tap waiting for the gate.
  NotificationTap? get pending => _pending;

  /// Queues [tap]; delivers it now if the gate is open.
  Future<void> add(NotificationTap tap) => _serialized(() async {
    if (tap.routeOnce && await _routed.contains(tap.routingKey)) {
      onDropped?.call(tap, 'already routed');
      return;
    }
    final replaced = _pending;
    if (replaced != null) onDropped?.call(replaced, 'replaced by a newer tap');
    _pending = tap;
    await _flush();
  });

  /// Opens or closes the gate. Opening delivers the waiting tap.
  Future<void> setReady({required bool ready}) => _serialized(() async {
    _ready = ready;
    await _flush();
  });

  Future<void> _flush() async {
    final tap = _pending;
    if (!_ready || tap == null) return;
    _pending = null;
    if (tap.routeOnce && !await _routed.markIfNew(tap.routingKey)) {
      onDropped?.call(tap, 'already routed');
      return;
    }
    await deliver(tap);
  }

  Future<void> _serialized(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
