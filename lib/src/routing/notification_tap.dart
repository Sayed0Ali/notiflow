import 'package:meta/meta.dart';
import 'package:notiflow/src/payload/notification_payload.dart';

/// Where a tap came from.
enum TapSource {
  /// A pushed notification brought the app back from the background.
  pushOpened,

  /// A pushed notification launched the app.
  pushLaunch,

  /// A kit-displayed notification, while the app was running.
  local,

  /// A kit-displayed notification launched the app.
  localLaunch,

  /// A button handled without opening the app.
  backgroundAction,
}

/// A user's tap on a notification, ready to route.
@immutable
class NotificationTap {
  /// Creates a tap.
  const NotificationTap({
    required this.payload,
    required this.source,
    this.actionId,
    this.input,
  });

  /// The message.
  final NotificationPayload payload;

  /// Where it came from.
  final TapSource source;

  /// The button tapped, or null for the notification itself.
  final String? actionId;

  /// Text typed into a reply button (`KitAction.reply`), if any.
  final String? input;

  /// Push taps can be reported twice by the platform (a repeated
  /// `getInitialMessage`, a hot restart); they are routed once per
  /// message. Local notifications can repeat (daily reminders), so each
  /// of their taps counts.
  bool get routeOnce =>
      source == TapSource.pushOpened || source == TapSource.pushLaunch;

  /// The id a tap is remembered by.
  String get routingKey =>
      actionId == null ? payload.id : '${payload.id}#$actionId';
}

/// Maps a tap to a screen. The app implements it with its own router.
abstract interface class NotificationRouter {
  /// Opens what [tap] points to. Called once per tap, only after the app
  /// called `setRoutingReady(true)`.
  Future<void> open(NotificationTap tap);
}
