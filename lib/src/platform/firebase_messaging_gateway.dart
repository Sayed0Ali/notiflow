import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';

/// `MessagingGateway` on firebase_messaging (FID registration mode).
class FirebaseMessagingGateway implements MessagingGateway {
  /// Creates the gateway. `Firebase.initializeApp` must have run before
  /// its first call; creating it never throws, so `Notiflow.init` can log a
  /// missing Firebase setup instead of failing.
  FirebaseMessagingGateway([FirebaseMessaging? messaging])
    : _injected = messaging;

  final FirebaseMessaging? _injected;

  FirebaseMessaging get _messaging => _injected ?? FirebaseMessaging.instance;

  bool get _isApple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void registerBackgroundHandler() =>
      FirebaseMessaging.onBackgroundMessage(notiflowBackgroundMessage);

  @override
  Stream<KitRemoteMessage> get onMessage =>
      FirebaseMessaging.onMessage.map(toKitMessage);

  @override
  Stream<KitRemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp.map(toKitMessage);

  @override
  Stream<String> get onRegistered => _messaging.onRegistered;

  @override
  Future<KitRemoteMessage?> getInitialMessage() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? null : toKitMessage(message);
  }

  @override
  Future<void> register() => _messaging.register();

  @override
  Future<String?> apnsToken() async =>
      _isApple ? await _messaging.getAPNSToken() : 'not-apple';

  @override
  Future<NotificationPermission> permission() async =>
      _map((await _messaging.getNotificationSettings()).authorizationStatus);

  @override
  Future<NotificationPermission> requestPermission({
    required bool provisional,
  }) async => _map(
    (await _messaging.requestPermission(
      provisional: provisional,
    )).authorizationStatus,
  );

  @override
  Future<void> setForegroundPresentation() =>
      _messaging.setForegroundNotificationPresentationOptions(badge: true);

  @override
  Future<void> subscribe(String topic) => _messaging.subscribeToTopic(topic);

  @override
  Future<void> unsubscribe(String topic) =>
      _messaging.unsubscribeFromTopic(topic);

  NotificationPermission _map(AuthorizationStatus status) => switch (status) {
    AuthorizationStatus.authorized => NotificationPermission.granted,
    AuthorizationStatus.provisional => NotificationPermission.provisional,
    AuthorizationStatus.notDetermined => NotificationPermission.notDetermined,
    // iOS asks once: a refusal there is final.
    AuthorizationStatus.denied =>
      _isApple
          ? NotificationPermission.permanentlyDenied
          : NotificationPermission.denied,
    AuthorizationStatus.deniedPermanently =>
      NotificationPermission.permanentlyDenied,
  };

  /// Converts a plugin message; also used by the background isolate.
  static KitRemoteMessage toKitMessage(RemoteMessage message) {
    final notification = message.notification;
    return KitRemoteMessage(
      messageId: message.messageId,
      data: Map<String, Object?>.of(message.data),
      title: notification?.title,
      body: notification?.body,
      imageUrl:
          notification?.android?.imageUrl ?? notification?.apple?.imageUrl,
      hasNotification: notification != null,
      actionId: message.actionIdentifier,
    );
  }
}
