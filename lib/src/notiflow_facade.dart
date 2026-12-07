import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/config/foreground_policy.dart';
import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/conversation_store.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/display/message_pipeline.dart';
import 'package:notiflow/src/display/seen_messages.dart';
import 'package:notiflow/src/observability/notification_observer.dart';
import 'package:notiflow/src/payload/notification_payload.dart';
import 'package:notiflow/src/payload/payload_parser.dart';
import 'package:notiflow/src/platform/firebase_messaging_gateway.dart';
import 'package:notiflow/src/platform/fln_gateway.dart';
import 'package:notiflow/src/platform/key_value_store.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';
import 'package:notiflow/src/platform/shared_preferences_store.dart';
import 'package:notiflow/src/platform/timezone_gateway.dart';
import 'package:notiflow/src/registration/device_registration.dart';
import 'package:notiflow/src/registration/registration_sync.dart';
import 'package:notiflow/src/routing/notification_tap.dart';
import 'package:notiflow/src/routing/pending_tap_queue.dart';
import 'package:notiflow/src/schedule/reminder.dart';
import 'package:notiflow/src/schedule/reminder_scheduler.dart';
import 'package:notiflow/src/storage_keys.dart';

/// A message the app gets while open instead of a system notification.
@immutable
class ForegroundMessage {
  /// Creates the message.
  const ForegroundMessage(this.payload, this.mode);

  /// The message.
  final NotificationPayload payload;

  /// `inApp` (show your own banner) or `silent` (e.g. refresh data).
  final ForegroundMode mode;
}

/// The single entry point of the package.
///
/// Call `Firebase.initializeApp` first, then `init` once, before
/// `runApp` (so a cold-start tap is caught). Everything else is safe to
/// call afterwards from anywhere.
class Notiflow {
  Notiflow._();

  /// A separate instance for tests; apps use `instance`.
  @visibleForTesting
  factory Notiflow.forTesting() => Notiflow._();

  /// The one instance for the app (plugins are process-wide singletons).
  static final Notiflow instance = Notiflow._();

  final _permissionController =
      StreamController<NotificationPermission>.broadcast();
  final _foregroundController = StreamController<ForegroundMessage>.broadcast();
  // Broadcast, so listening twice is safe. Actions that arrive while
  // nobody listens (stored while the app was closed) wait in
  // `_pendingActions` and go to the first listener.
  late final _actionsController = StreamController<NotificationTap>.broadcast(
    onListen: _flushActions,
  );
  final _pendingActions = <NotificationTap>[];
  final _subscriptions = <StreamSubscription<Object?>>[];
  final PayloadParser _parser = const PayloadParser();

  bool _initialized = false;
  bool _fcmRegistered = false;
  late NotificationConfig _config;
  late NotificationRouter _router;
  late NotificationObserver _observer;
  late MessagingGateway _messaging;
  late LocalNotificationsGateway _local;
  late KeyValueStore _store;
  late TimeZoneGateway _timeZones;
  late MessagePipeline _pipeline;
  late PendingTapQueue _taps;
  late RegistrationSync _registration;
  late ReminderScheduler _reminders;
  late DateTime Function() _now;
  late Future<void> Function(Duration) _sleep;
  AppLifecycleListener? _lifecycle;
  String _locale = 'en';
  bool _discreet = true;
  String _timezone = 'UTC';
  NotificationPermission _permission = NotificationPermission.notDetermined;

  /// Whether `init` ran.
  bool get isInitialized => _initialized;

  /// The last known permission.
  NotificationPermission get permission => _permission;

  /// Permission changes (also those made in system settings, seen when
  /// the app resumes).
  Stream<NotificationPermission> get permissionChanges =>
      _permissionController.stream;

  /// Messages the foreground policy hands to the app (`inApp`, `silent`).
  Stream<ForegroundMessage> get foregroundMessages =>
      _foregroundController.stream;

  /// Buttons tapped without opening the app. Actions that arrived before
  /// anyone listened go to the first listener.
  Stream<NotificationTap> get backgroundActions => _actionsController.stream;

  /// Local reminders.
  ReminderScheduler get reminders {
    _ensureInit();
    return _reminders;
  }

  /// This installation's Firebase Installation ID, once registered.
  String? get installationId =>
      _initialized ? _registration.installationId : null;

  /// Starts the kit.
  ///
  /// [router] opens taps once `setRoutingReady(true)` is called.
  /// [registrar] sends the installation to your backend (optional for
  /// apps that only use topics or local reminders). [locale] and
  /// [discreet] can change later through `updateDevice`.
  ///
  /// [legacyToken] is for apps moving from FCM tokens: pass the token an
  /// earlier release stored, and the backend gets it once as
  /// `replacesToken`, so it can delete the token row and the phone isn't
  /// notified twice. See `doc/migrating-from-tokens.md`.
  ///
  /// [backgroundHandler] runs buttons tapped without opening the app
  /// (a reply, "Mark done") right away, in a background isolate. It must
  /// be a top-level or static function marked
  /// `@pragma('vm:entry-point')`. Without it, those actions wait for
  /// the app on [backgroundActions].
  Future<void> init({
    required NotificationConfig config,
    required NotificationRouter router,
    DeviceRegistrar? registrar,
    NotificationObserver? observer,
    String locale = 'en',
    bool discreet = true,
    String? appVersion,
    String? legacyToken,
    bool preferExactReminders = false,
    NotiflowBackgroundHandler? backgroundHandler,
    @visibleForTesting MessagingGateway? messaging,
    @visibleForTesting LocalNotificationsGateway? local,
    @visibleForTesting KeyValueStore? store,
    @visibleForTesting TimeZoneGateway? timeZones,
    @visibleForTesting DevicePlatform? platform,
    @visibleForTesting DateTime Function()? now,
    @visibleForTesting Future<void> Function(Duration)? sleep,
    @visibleForTesting bool listenToLifecycle = true,
  }) async {
    if (_initialized) {
      _observer.log(NotificationLogLevel.warning, 'init called twice');
      return;
    }
    _config = config;
    _router = router;
    _observer = observer ?? const SilentNotificationObserver();
    _locale = locale;
    _discreet = discreet;
    _now = now ?? DateTime.now;
    _sleep = sleep ?? Future<void>.delayed;
    _messaging = messaging ?? FirebaseMessagingGateway();
    _local = local ?? FlnGateway();
    _store = store ?? await SharedPreferencesStore.open();
    _timeZones = timeZones ?? FlutterTimeZoneGateway();
    _pipeline = _newPipeline();
    _taps = PendingTapQueue(
      deliver: _deliver,
      routed: SeenMessages(_store, storageKey: StorageKeys.routed),
      onDropped: (tap, reason) => _observer.log(
        NotificationLogLevel.info,
        'tap ${tap.payload.id} not routed: $reason',
      ),
    );
    _registration = RegistrationSync(
      store: _store,
      platform: platform ?? _devicePlatform(),
      observer: _observer,
      registrar: registrar,
      now: _now,
      sleep: _sleep,
    )..setLegacyToken(legacyToken);
    _reminders = ReminderScheduler(
      local: _local,
      store: _store,
      config: () => _config,
      texts: _reminderTexts,
      preferExact: preferExactReminders,
    );
    _initialized = true;

    await _guard('time zone', () async {
      _timezone = await _timeZones.useDeviceZone();
    });
    await _guard('background handler', () async {
      if (!await saveBackgroundHandler(_store, backgroundHandler)) {
        _observer.log(
          NotificationLogLevel.error,
          'backgroundHandler must be a top-level or static function',
        );
      }
    });
    await _saveBackgroundSettings();
    await _guard('local notifications', () async {
      await _local.initialize(
        config: config,
        onResponse: (response) => unawaited(_onLocalResponse(response)),
      );
      await _local.createChannels(config.channels);
    });
    await _guard('messaging', () async {
      _messaging.registerBackgroundHandler();
      await _messaging.setForegroundPresentation();
      _subscriptions.addAll([
        _messaging.onMessage.listen((m) => unawaited(_onForeground(m))),
        _messaging.onMessageOpenedApp.listen(
          (m) => unawaited(_onPushTap(m, launch: false)),
        ),
        _messaging.onRegistered.listen((id) => unawaited(_onRegistered(id))),
      ]);
      final initial = await _messaging.getInitialMessage();
      if (initial != null) await _onPushTap(initial, launch: true);
    });
    await _guard('launch tap', () async {
      final response = await _local.launchResponse();
      if (response != null) await _onLocalResponse(response, launch: true);
    });
    await _guard('background actions', _drainBackgroundActions);
    await _registration.update(
      locale: locale,
      timezone: _timezone,
      appVersion: appVersion,
      discreet: discreet,
    );
    await refreshPermission();
    if (listenToLifecycle) {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(_onResume()));
    }
  }

  /// Reads the permission again and applies it.
  Future<NotificationPermission> refreshPermission() async {
    _ensureInit();
    var permission = _permission;
    await _guard('permission', () async {
      permission = await _messaging.permission();
    });
    await _applyPermission(permission);
    return permission;
  }

  /// Asks for permission. Call it at a moment that explains why, never at
  /// launch. [provisional] asks for quiet delivery on iOS (no prompt).
  Future<NotificationPermission> requestPermission({
    bool provisional = false,
  }) async {
    _ensureInit();
    var permission = _permission;
    await _guard('request permission', () async {
      permission = await _messaging.requestPermission(provisional: provisional);
    });
    await _applyPermission(permission);
    return permission;
  }

  /// Opens the app's notification settings (for `permanentlyDenied`).
  Future<void> openSystemSettings() {
    _ensureInit();
    return _guard('open settings', _local.openSettings);
  }

  /// Opens (true) or closes (false) the routing gate. Open it when the
  /// first screen can be replaced (splash done, session known, unlocked);
  /// close it while App Lock covers the app.
  Future<void> setRoutingReady({required bool ready}) {
    _ensureInit();
    return _taps.setReady(ready: ready);
  }

  /// A user signed in or the session was restored.
  Future<void> attachUser(String userId) {
    _ensureInit();
    return _registration.attachUser(userId);
  }

  /// The user signed out or became a guest.
  Future<void> detachUser() {
    _ensureInit();
    return _registration.detachUser();
  }

  /// Language or discreet mode changed. Reminders are rescheduled with the
  /// new texts.
  Future<void> updateDevice({String? locale, bool? discreet}) async {
    _ensureInit();
    final changed =
        (locale != null && locale != _locale) ||
        (discreet != null && discreet != _discreet);
    _locale = locale ?? _locale;
    _discreet = discreet ?? _discreet;
    await _saveBackgroundSettings();
    await _registration.update(locale: _locale, discreet: _discreet);
    if (changed) await _guard('reminders', _reminders.rescheduleAll);
  }

  /// Replaces the configuration, e.g. with channel names in a new
  /// language. iOS button titles change on the next launch.
  Future<void> updateConfig(NotificationConfig config) async {
    _ensureInit();
    _config = config;
    _pipeline = _newPipeline();
    await _saveBackgroundSettings();
    await _guard('channels', () => _local.createChannels(config.channels));
  }

  /// Subscribes to [topic]; kept across installation id changes.
  Future<void> subscribe(String topic) async {
    _ensureInit();
    final topics = await _topics();
    await _store.setStringList(StorageKeys.topics, {...topics, topic}.toList());
    await _guard('subscribe $topic', () => _messaging.subscribe(topic));
  }

  /// Unsubscribes from [topic].
  Future<void> unsubscribe(String topic) async {
    _ensureInit();
    final topics = await _topics();
    await _store.setStringList(
      StorageKeys.topics,
      topics.where((t) => t != topic).toList(),
    );
    await _guard('unsubscribe $topic', () => _messaging.unsubscribe(topic));
  }

  /// The user read [conversation] (e.g. opened its chat screen): removes
  /// its notification and forgets the lines kept for it.
  Future<void> clearConversation(String conversation) async {
    _ensureInit();
    await ConversationStore(_store).clear(conversation);
    await _guard(
      'clear $conversation',
      () => _local.cancelConversation(conversation),
    );
  }

  /// Retries a device sync that failed (call it when back online).
  Future<void> retryPendingSync() {
    _ensureInit();
    return _registration.sync();
  }

  /// Stops listening. For tests and hot-restart-safe teardown.
  @visibleForTesting
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  MessagePipeline _newPipeline() => MessagePipeline(
    decider: DisplayDecider(_config),
    seen: SeenMessages(_store, storageKey: StorageKeys.seen),
    conversations: ConversationStore(_store),
    local: _local,
    observer: _observer,
    now: _now,
  );

  Future<void> _applyPermission(NotificationPermission permission) async {
    final changed = permission != _permission;
    _permission = permission;
    if (changed) _permissionController.add(permission);
    if (permission.allowsDelivery) await _registerWithFcm();
    await _registration.update(pushEnabled: permission.allowsDelivery);
  }

  Future<void> _registerWithFcm() async {
    if (_fcmRegistered) return;
    await _guard('register', () async {
      // iOS needs the APNs token before any FCM call.
      String? token;
      for (var attempt = 0; attempt < 3 && token == null; attempt++) {
        if (attempt > 0) await _sleep(const Duration(seconds: 3));
        token = await _messaging.apnsToken();
      }
      if (token == null) {
        _observer.log(
          NotificationLogLevel.warning,
          'no APNs token yet (simulator, or push capability missing)',
        );
        return;
      }
      await _messaging.register();
      _fcmRegistered = true;
    });
  }

  Future<void> _onRegistered(String installationId) async {
    final last = await _store.getString(StorageKeys.lastInstallationId);
    await _store.setString(StorageKeys.lastInstallationId, installationId);
    if (last != null && last != installationId) {
      for (final topic in await _topics()) {
        await _guard('resubscribe $topic', () => _messaging.subscribe(topic));
      }
    }
    await _registration.setInstallationId(installationId);
  }

  Future<void> _onForeground(KitRemoteMessage message) async {
    final decision = await _pipeline.handle(
      message,
      inForeground: true,
      discreet: _discreet,
      locale: _locale,
    );
    if (decision is ForwardToApp) {
      _foregroundController.add(
        ForegroundMessage(decision.payload, decision.mode),
      );
    }
  }

  Future<void> _onPushTap(
    KitRemoteMessage message, {
    required bool launch,
  }) async {
    final payload = _parser
        .parse(
          message.data,
          fallbackId: message.messageId,
          title: message.title,
          body: message.body,
          imageUrl: message.imageUrl,
        )
        .payload;
    if (payload == null) {
      _observer.log(NotificationLogLevel.warning, 'tap on an unusable push');
      return;
    }
    await _addTap(
      NotificationTap(
        payload: payload,
        source: launch ? TapSource.pushLaunch : TapSource.pushOpened,
        actionId: message.actionId,
      ),
    );
  }

  Future<void> _onLocalResponse(
    LocalResponse response, {
    bool launch = false,
  }) async {
    final payload = _decodeLocal(response.payload);
    if (payload == null) {
      _observer.log(NotificationLogLevel.warning, 'tap on an unknown local');
      return;
    }
    final input = response.input;
    if (input != null) {
      await _guard(
        'reply',
        () => _pipeline.handleReply(
          payload,
          input,
          discreet: _discreet,
          locale: _locale,
        ),
      );
    }
    await _addTap(
      NotificationTap(
        payload: payload,
        source: launch ? TapSource.localLaunch : TapSource.local,
        actionId: response.actionId,
        input: response.input,
      ),
    );
  }

  Future<void> _addTap(NotificationTap tap) async {
    final conversation = tap.payload.conversation;
    if (conversation != null && tap.input == null) {
      // Opening a conversation reads it: start its notification afresh.
      await ConversationStore(_store).clear(conversation);
    }
    _observer.onEvent(
      NotificationEvent(
        tap.actionId == null
            ? NotificationEventKind.opened
            : NotificationEventKind.actionTapped,
        messageId: tap.payload.id,
        type: tap.payload.type,
        actionId: tap.actionId,
      ),
    );
    await _taps.add(tap);
  }

  Future<void> _deliver(NotificationTap tap) =>
      _guard('route ${tap.payload.id}', () => _router.open(tap));

  Future<void> _drainBackgroundActions() async {
    await _store.reload();
    final stored = await _store.getStringList(StorageKeys.backgroundActions);
    if (stored == null || stored.isEmpty) return;
    await _store.remove(StorageKeys.backgroundActions);
    for (final text in stored) {
      final tap = _decodeAction(text);
      if (tap == null) {
        _observer.log(NotificationLogLevel.warning, 'unreadable stored action');
        continue;
      }
      final payload = tap.payload;
      _observer.onEvent(
        NotificationEvent(
          NotificationEventKind.actionTapped,
          messageId: payload.id,
          type: payload.type,
          actionId: tap.actionId,
        ),
      );
      _emitAction(tap);
    }
  }

  NotificationTap? _decodeAction(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return null;
      final payload = _decodeLocal(json['payload'] as String?);
      if (payload == null) return null;
      return NotificationTap(
        payload: payload,
        source: TapSource.backgroundAction,
        actionId: json['actionId'] as String?,
        input: json['input'] as String?,
      );
    } on Object {
      // FormatException, or a field of the wrong type.
      return null;
    }
  }

  void _emitAction(NotificationTap tap) {
    if (_actionsController.hasListener) {
      _actionsController.add(tap);
    } else {
      _pendingActions.add(tap);
    }
  }

  void _flushActions() {
    final pending = List.of(_pendingActions);
    _pendingActions.clear();
    pending.forEach(_actionsController.add);
  }

  NotificationPayload? _decodeLocal(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return null;
      return _parser.parse(json).payload;
    } on FormatException {
      return null;
    }
  }

  Future<void> _onResume() async {
    await refreshPermission();
    await _guard('background actions', _drainBackgroundActions);
    await _guard('time zone change', () async {
      final zone = await _timeZones.useDeviceZone();
      if (zone == _timezone) return;
      _timezone = zone;
      await _registration.update(timezone: zone);
      await _reminders.rescheduleAll();
    });
    await _registration.sync();
  }

  ({String title, String body}) _reminderTexts(Reminder reminder) {
    final privacy = reminder.privacy ?? _config.privacy.level;
    if (_discreet && privacy != PrivacyLevel.public) {
      return (
        title: _config.privacy.titleFor(_locale),
        body: _config.privacy.bodyFor(_locale),
      );
    }
    return (title: reminder.title, body: reminder.body);
  }

  Future<List<String>> _topics() async =>
      await _store.getStringList(StorageKeys.topics) ?? const [];

  Future<void> _saveBackgroundSettings() => _guard(
    'save background settings',
    () => BackgroundSettings(
      config: _config,
      locale: _locale,
      discreet: _discreet,
    ).write(_store),
  );

  Future<void> _guard(String what, Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      _observer.log(
        NotificationLogLevel.error,
        '$what failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _ensureInit() {
    if (!_initialized) {
      throw StateError('Notiflow.init must be called first');
    }
  }

  static DevicePlatform _devicePlatform() =>
      defaultTargetPlatform == TargetPlatform.iOS
      ? DevicePlatform.ios
      : DevicePlatform.android;
}
