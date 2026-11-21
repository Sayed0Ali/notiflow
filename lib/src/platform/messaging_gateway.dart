import 'package:meta/meta.dart';

/// The notification permission, the same on both platforms.
enum NotificationPermission {
  /// Never asked.
  notDetermined,

  /// Allowed.
  granted,

  /// iOS quiet delivery, allowed without asking.
  provisional,

  /// Refused, and the system will ask again.
  denied,

  /// Refused, and only system settings can change it.
  permanentlyDenied;

  /// Whether notifications can be delivered.
  bool get allowsDelivery => this == granted || this == provisional;
}

/// A push message as the kit needs it, free of plugin types.
@immutable
class KitRemoteMessage {
  /// Creates a message.
  const KitRemoteMessage({
    required this.data,
    this.messageId,
    this.title,
    this.body,
    this.imageUrl,
    this.hasNotification = false,
    this.actionId,
  });

  /// The FCM message id.
  final String? messageId;

  /// The `data` map.
  final Map<String, Object?> data;

  /// Title of the notification block.
  final String? title;

  /// Body of the notification block.
  final String? body;

  /// Image of the notification block.
  final String? imageUrl;

  /// Whether it had a notification block (the OS displays those itself
  /// when the app is not in the foreground).
  final bool hasNotification;

  /// iOS action button that opened the app, if any.
  final String? actionId;
}

/// Firebase Cloud Messaging, as the kit uses it.
abstract interface class MessagingGateway {
  /// Sends background messages to the kit's top-level handler.
  void registerBackgroundHandler();

  /// Messages received while the app is in the foreground.
  Stream<KitRemoteMessage> get onMessage;

  /// Taps on a pushed notification that brought the app back.
  Stream<KitRemoteMessage> get onMessageOpenedApp;

  /// The Firebase Installation ID each time registration completes.
  Stream<String> get onRegistered;

  /// The tap that launched the app from terminated, once.
  Future<KitRemoteMessage?> getInitialMessage();

  /// Registers this installation; the id arrives on `onRegistered`.
  Future<void> register();

  /// iOS: the APNs token, which must exist before `register`. Other
  /// platforms: a non-null placeholder.
  Future<String?> apnsToken();

  /// Current permission.
  Future<NotificationPermission> permission();

  /// Asks for permission.
  Future<NotificationPermission> requestPermission({required bool provisional});

  /// Turns off iOS's own foreground alerts (the kit shows them), keeps
  /// badge updates.
  Future<void> setForegroundPresentation();

  /// Subscribes to [topic].
  Future<void> subscribe(String topic);

  /// Unsubscribes from [topic].
  Future<void> unsubscribe(String topic);
}
