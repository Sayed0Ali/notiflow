import 'dart:async';
import 'dart:convert';
import 'dart:ui' show CallbackHandle, DartPluginRegistrant, PluginUtilities;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/conversation_store.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/display/message_pipeline.dart';
import 'package:notiflow/src/display/seen_messages.dart';
import 'package:notiflow/src/observability/notification_observer.dart';
import 'package:notiflow/src/payload/payload_parser.dart';
import 'package:notiflow/src/platform/firebase_messaging_gateway.dart';
import 'package:notiflow/src/platform/fln_gateway.dart';
import 'package:notiflow/src/platform/key_value_store.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/shared_preferences_store.dart';
import 'package:notiflow/src/routing/notification_tap.dart';
import 'package:notiflow/src/storage_keys.dart';

/// What the background isolate needs, saved by `Notiflow.init`.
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
Future<void> notiflowBackgroundMessage(RemoteMessage message) async {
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
    conversations: ConversationStore(store),
  ).handle(
    FirebaseMessagingGateway.toKitMessage(message),
    inForeground: false,
    discreet: settings.discreet,
    locale: settings.locale,
  );
}

/// Handles a button tapped without opening the app (a reply, "Mark
/// done"), in a background isolate. Pass a top-level or static function
/// marked `@pragma('vm:entry-point')` to `Notiflow.init`. If it throws,
/// the action is kept for `Notiflow.backgroundActions` instead.
typedef NotiflowBackgroundHandler = Future<void> Function(NotificationTap tap);

/// A button tapped without opening the app. The app's
/// `backgroundHandler` runs it now; without one (or if it throws) it is
/// stored, and the app receives it on `Notiflow.backgroundActions` when
/// it next runs.
@pragma('vm:entry-point')
void notiflowBackgroundResponse(NotificationResponse response) {
  unawaited(
    _onBackgroundAction(response.payload, response.actionId, response.input),
  );
}

Future<void> _onBackgroundAction(
  String? payload,
  String? actionId,
  String? input,
) async {
  DartPluginRegistrant.ensureInitialized();
  final store = await SharedPreferencesStore.open();
  await handleBackgroundAction(
    store,
    payload: payload,
    actionId: actionId,
    input: input,
    resolve: _resolveHandler,
  );
  if (input != null && payload != null) {
    await redrawAfterReply(store, FlnGateway(), payload: payload, input: input);
  }
}

/// After a reply from the notification, redraws its conversation (or
/// removes it), so Android stops showing a spinner on it.
Future<void> redrawAfterReply(
  KeyValueStore store,
  LocalNotificationsGateway local, {
  required String payload,
  required String input,
}) async {
  try {
    final settings = await BackgroundSettings.read(store);
    final json = jsonDecode(payload);
    if (settings == null || json is! Map<String, Object?>) return;
    final parsed = const PayloadParser().parse(json).payload;
    if (parsed == null) return;
    await local.initialize(config: settings.config, onResponse: (_) {});
    await MessagePipeline(
      decider: DisplayDecider(settings.config),
      seen: SeenMessages(store, storageKey: StorageKeys.seen),
      conversations: ConversationStore(store),
      local: local,
      observer: const SilentNotificationObserver(),
    ).handleReply(
      parsed,
      input,
      discreet: settings.discreet,
      locale: settings.locale,
    );
  } on Object catch (error) {
    debugPrint('notiflow: reply not redrawn ($error)');
  }
}

NotiflowBackgroundHandler? _resolveHandler(int rawHandle) {
  final callback = PluginUtilities.getCallbackFromHandle(
    CallbackHandle.fromRawHandle(rawHandle),
  );
  return callback is NotiflowBackgroundHandler ? callback : null;
}

/// Saves [handler] for the background isolate, or forgets it when null.
/// Returns false when [handler] isn't a top-level or static function.
Future<bool> saveBackgroundHandler(
  KeyValueStore store,
  NotiflowBackgroundHandler? handler,
) async {
  if (handler == null) {
    await store.remove(StorageKeys.backgroundHandler);
    return true;
  }
  final handle = PluginUtilities.getCallbackHandle(handler);
  if (handle == null) return false;
  await store.setString(
    StorageKeys.backgroundHandler,
    '${handle.toRawHandle()}',
  );
  return true;
}

/// Runs the saved handler for an action, else stores the action.
Future<void> handleBackgroundAction(
  KeyValueStore store, {
  required String? payload,
  required String? actionId,
  required String? input,
  required NotiflowBackgroundHandler? Function(int rawHandle) resolve,
}) async {
  await store.reload();
  final raw = int.tryParse(
    await store.getString(StorageKeys.backgroundHandler) ?? '',
  );
  final handler = raw == null ? null : resolve(raw);
  final tap = handler == null ? null : _tapFrom(payload, actionId, input);
  if (handler != null && tap != null) {
    try {
      await handler(tap);
      return;
    } on Object catch (error) {
      debugPrint('notiflow: background handler failed ($error)');
    }
  }
  await recordBackgroundAction(
    store,
    payload: payload,
    actionId: actionId,
    input: input,
  );
}

NotificationTap? _tapFrom(String? payload, String? actionId, String? input) {
  if (payload == null) return null;
  try {
    final json = jsonDecode(payload);
    if (json is! Map<String, Object?>) return null;
    final parsed = const PayloadParser().parse(json).payload;
    if (parsed == null) return null;
    return NotificationTap(
      payload: parsed,
      source: TapSource.backgroundAction,
      actionId: actionId,
      input: input,
    );
  } on FormatException {
    return null;
  }
}

/// Appends an action to the stored list (at most 20 are kept).
Future<void> recordBackgroundAction(
  KeyValueStore store, {
  required String? payload,
  required String? actionId,
  String? input,
}) async {
  await store.reload();
  final list = await store.getStringList(StorageKeys.backgroundActions);
  final next = [
    ...?list,
    jsonEncode({'payload': payload, 'actionId': actionId, 'input': ?input}),
  ];
  await store.setStringList(
    StorageKeys.backgroundActions,
    next.length > 20 ? next.sublist(next.length - 20) : next,
  );
}
