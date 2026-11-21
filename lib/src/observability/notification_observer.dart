import 'package:meta/meta.dart';
import 'package:notification_kit/src/display/display_decider.dart';

/// What happened to a message.
enum NotificationEventKind {
  /// A message arrived (foreground or background).
  received,

  /// A notification was displayed by the kit or the OS.
  displayed,

  /// The user tapped a notification.
  opened,

  /// The user tapped a notification button.
  actionTapped,

  /// The message was ignored; see `dropReason`.
  dropped,
}

/// One analytics-friendly event. It carries ids and types, never text.
@immutable
class NotificationEvent {
  /// Creates an event.
  const NotificationEvent(
    this.kind, {
    required this.messageId,
    required this.type,
    this.dropReason,
    this.actionId,
  });

  /// What happened.
  final NotificationEventKind kind;

  /// The message id (null when the message had none).
  final String? messageId;

  /// The message type.
  final String? type;

  /// Why it was dropped.
  final DropReason? dropReason;

  /// The button tapped.
  final String? actionId;

  @override
  String toString() =>
      'NotificationEvent(${kind.name}, $type, $messageId'
      '${dropReason == null ? '' : ', ${dropReason!.name}'}'
      '${actionId == null ? '' : ', action $actionId'})';
}

/// Log levels of the kit.
enum NotificationLogLevel {
  /// Details for debugging.
  debug,

  /// Normal operation.
  info,

  /// Something was ignored or retried.
  warning,

  /// Something failed.
  error,
}

/// Receives the kit's events and logs. No analytics SDK is assumed.
abstract interface class NotificationObserver {
  /// Called for every event.
  void onEvent(NotificationEvent event);

  /// Called for every log line.
  void log(
    NotificationLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  });
}

/// An observer that ignores everything.
class SilentNotificationObserver implements NotificationObserver {
  /// Creates the observer.
  const SilentNotificationObserver();

  @override
  void onEvent(NotificationEvent event) {}

  @override
  void log(
    NotificationLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {}
}
