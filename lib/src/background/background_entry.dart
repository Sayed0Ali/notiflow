import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:notification_kit/src/config/notification_config.dart';
import 'package:notification_kit/src/display/display_decider.dart';
import 'package:notification_kit/src/display/message_pipeline.dart';
import 'package:notification_kit/src/display/seen_messages.dart';
import 'package:notification_kit/src/observability/notification_observer.dart';
import 'package:notification_kit/src/platform/firebase_messaging_gateway.dart';
import 'package:notification_kit/src/platform/fln_gateway.dart';
import 'package:notification_kit/src/platform/key_value_store.dart';
import 'package:notification_kit/src/platform/shared_preferences_store.dart';
import 'package:notification_kit/src/storage_keys.dart';

/// What the background isolate needs, saved by `NotificationKit.init`.
class BackgroundSettings {
  /// Creates the settings.
  const BackgroundSettings({
    required this.config,
    required this.locale,
    required this.discreet,
  });

  /// The app's configuration.
  final NotificationConfig config;

  /// Language of the generic texts.
  final String locale;

  /// Discreet mode.
  final bool discreet;

  /// Reads the saved settings, or null before the first `init`.
  static Future<BackgroundSettings?> read(KeyValueStore store) async {
    await store.reload();
    final text = await store.getString(StorageKeys.backgroundSettings);
    if (text == null) return null;
    final json = jsonDecode(text) as Map<String, Object?>;
    return BackgroundSettings(
      config: NotificationConfig.fromJson(
        json['config']! as Map<String, Object?>,
      ),
      locale: json['locale']! as String,
      discreet: json['discreet']! as bool,
    );
  }

  /// Saves the settings.
  Future<void> write(KeyValueStore store) => store.setString(
    StorageKeys.backgroundSettings,
    jsonEncode({
      'config': config.toJson(),
      'locale': locale,
      'discreet': discreet,
    }),
  );
}

/// FCM background handler (Android isolate; iOS with content-available).
/// No app code runs here: parse, de-dup, maybe display, done.
@pragma('vm:entry-point')
Future<void> notificationKitBackgroundMessage(RemoteMessage message) async {
  DartPluginRegistrant.ensureInitialized();
  final store = await SharedPreferencesStore.open();
  final settings = await BackgroundSettings.read(store);
  if (settings == null) return;
  final local = FlnGateway();
  await local.initialize(config: settings.config, onResponse: (_) {});
  await MessagePipeline(
    decider: DisplayDecider(settings.config),
    seen: SeenMessages(store, storageKey: StorageKeys.seen),
    local: local,
    observer: const SilentNotificationObserver(),
  ).handle(
    FirebaseMessagingGateway.toKitMessage(message),
    inForeground: false,
    discreet: settings.discreet,
    locale: settings.locale,
  );
}

/// A button tapped without opening the app. It is stored, and the app
/// receives it on `NotificationKit.backgroundActions` when it next runs.
@pragma('vm:entry-point')
void notificationKitBackgroundResponse(NotificationResponse response) {
  unawaited(_recordAction(response.payload, response.actionId));
}

Future<void> _recordAction(String? payload, String? actionId) async {
  DartPluginRegistrant.ensureInitialized();
  final store = await SharedPreferencesStore.open();
  await recordBackgroundAction(store, payload: payload, actionId: actionId);
}

/// Appends an action to the stored list (at most 20 are kept).
Future<void> recordBackgroundAction(
  KeyValueStore store, {
  required String? payload,
  required String? actionId,
}) async {
  await store.reload();
  final list = await store.getStringList(StorageKeys.backgroundActions);
  final next = [
    ...?list,
    jsonEncode({'payload': payload, 'actionId': actionId}),
  ];
  await store.setStringList(
    StorageKeys.backgroundActions,
    next.length > 20 ? next.sublist(next.length - 20) : next,
  );
}
