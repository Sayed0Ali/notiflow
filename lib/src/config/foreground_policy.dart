import 'package:meta/meta.dart';
import 'package:notification_kit/src/config/type_lookup.dart';

/// What happens to a message that arrives while the app is open.
enum ForegroundMode {
  /// A system notification, as if the app were closed.
  show,

  /// No system notification; the app gets it to show its own banner.
  inApp,

  /// No system notification; the app gets it, e.g. to refresh data.
  silent,
}

/// The foreground mode per message type.
@immutable
class ForegroundPolicy {
  /// Creates a policy. Keys of [byType] match a type exactly or as a
  /// dotted prefix (`message` covers `message.new`).
  const ForegroundPolicy({
    this.fallback = ForegroundMode.show,
    this.byType = const {},
  });

  /// The mode for types [byType] doesn't cover.
  final ForegroundMode fallback;

  /// Modes per type or type prefix.
  final Map<String, ForegroundMode> byType;

  /// The mode for messages of [type].
  ForegroundMode modeFor(String type) => lookupByType(byType, type) ?? fallback;
}
