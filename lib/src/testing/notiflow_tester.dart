// The tester drives Notiflow through its test seams on purpose.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:meta/meta.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/notiflow_facade.dart';
import 'package:notiflow/src/observability/notification_observer.dart';
import 'package:notiflow/src/payload/notification_payload.dart';
import 'package:notiflow/src/payload/payload_parser.dart';
import 'package:notiflow/src/platform/fln_gateway.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';
import 'package:notiflow/src/registration/device_registration.dart';
import 'package:notiflow/src/routing/notification_tap.dart';
import 'package:notiflow/src/testing/fake_gateways.dart';
import 'package:notiflow/src/testing/memory_key_value_store.dart';

/// A notification notiflow displayed during a test.
@immutable
class ShownNotification {
  const ShownNotification._(this._decision);

  final ShowNotification _decision;

  /// The message it shows.
  NotificationPayload get payload => _decision.payload;

  /// The title on screen (generic in discreet mode).
  String get title => _decision.title;

  /// The body on screen (generic in discreet mode).
  String get body => _decision.body;

  /// The Android channel it went to.
  String get channelId => _decision.channel.id;

  /// How it is drawn.
  KitStyle get style => _decision.style;

  /// For a conversation: its lines on screen, oldest first.
  List<String> get conversationLines => [
    for (final line in _decision.conversation) line.text,
  ];

  /// Ids of its buttons.
  List<String> get actionIds => [
    for (final action in _decision.actions) action.id,
  ];
}

/// Runs a real `Notiflow` with in-memory stand-ins for Firebase and the
/// notification plugin, so you can test your router, registrar and
/// screens without a device:
///
/// ```dart
/// final tester = await NotiflowTester.start(config: config, router: router);
/// await tester.tapPush({'id': 'm1', 'type': 'booking', 'route': '/b/1'});
/// await tester.notiflow.setRoutingReady(ready: true);
/// expect(router.opened.single.payload.route, '/b/1');
/// ```
///
/// Each tester has its own `Notiflow`, so tests don't share state.
/// Call `dispose` in `tearDown`.
class NotiflowTester {
  NotiflowTester._(this.notiflow, this._messaging, this._local);

  /// Starts notiflow the way `Notiflow.instance.init` would.
  ///
  /// [permission] is what the system reports at launch.
  /// [launchedFrom] is the `data` of a push whose tap launched the app.
  /// [useDeviceNotifications] (integration tests on a device): display
  /// through the real notification plugin instead of recording; `shown`
  /// then stays empty.
  static Future<NotiflowTester> start({
    required NotificationConfig config,
    required NotificationRouter router,
    DeviceRegistrar? registrar,
    NotificationObserver? observer,
    String locale = 'en',
    bool discreet = false,
    String? appVersion,
    String? legacyToken,
    NotificationPermission permission = NotificationPermission.granted,
    Map<String, Object?>? launchedFrom,
    bool useDeviceNotifications = false,
  }) async {
    final messaging = FakeMessaging()
      ..status = permission
      ..initialMessage = launchedFrom == null
          ? null
          : KitRemoteMessage(data: launchedFrom, hasNotification: true);
    final fake = FakeLocal();
    final notiflow = Notiflow.forTesting();
    await notiflow.init(
      config: config,
      router: router,
      registrar: registrar,
      observer: observer,
      locale: locale,
      discreet: discreet,
      appVersion: appVersion,
      legacyToken: legacyToken,
      messaging: messaging,
      local: useDeviceNotifications ? FlnGateway() : fake,
      store: MemoryKeyValueStore(),
      timeZones: FakeTimeZones()..zone = 'UTC',
      listenToLifecycle: false,
      sleep: (_) async {},
    );
    return NotiflowTester._(notiflow, messaging, fake);
  }

  /// The notiflow under test: call its API as your app does.
  final Notiflow notiflow;

  final FakeMessaging _messaging;
  final FakeLocal _local;

  /// Notifications displayed so far, oldest first.
  List<ShownNotification> get shown => [
    for (final decision in _local.shown) ShownNotification._(decision),
  ];

  /// FCM finished registering: notiflow receives [installationId] (and
  /// syncs it to your registrar once a user is attached).
  Future<void> completeRegistration(String installationId) async {
    _messaging.registeredController.add(installationId);
    await _settle();
  }

  /// A push arrives while the app is open. The foreground policy decides:
  /// it is displayed (see `shown`) or sent to `foregroundMessages`.
  Future<void> receivePush(
    Map<String, Object?> data, {
    String? title,
    String? body,
  }) async {
    _messaging.onMessageController.add(
      KitRemoteMessage(data: data, title: title, body: body),
    );
    await _settle();
  }

  /// The user taps a pushed notification while the app is in the
  /// background. It reaches your router once the routing gate is open.
  Future<void> tapPush(Map<String, Object?> data, {String? actionId}) async {
    _messaging.openedController.add(
      KitRemoteMessage(data: data, hasNotification: true, actionId: actionId),
    );
    await _settle();
  }

  /// The user taps a notification notiflow displayed ([index] in `shown`,
  /// the latest by default), or one of its buttons. [input] is the text
  /// of a reply button.
  Future<void> tapShown({int? index, String? actionId, String? input}) async {
    final i = index ?? _local.payloads.length - 1;
    _local.onResponse!(
      LocalResponse(
        payload: _local.payloads[i],
        actionId: actionId,
        input: input,
      ),
    );
    await _settle();
  }

  /// Calls [handler] with the tap the background isolate would build for
  /// a button tapped without opening the app, on the message [data].
  /// Errors from [handler] reach the test.
  static Future<void> runBackgroundHandler(
    NotiflowBackgroundHandler handler, {
    required Map<String, Object?> data,
    required String actionId,
    String? input,
  }) {
    final payload = const PayloadParser().parse(data).payload;
    if (payload == null) {
      throw ArgumentError.value(data, 'data', 'has no message id');
    }
    return handler(
      NotificationTap(
        payload: payload,
        source: TapSource.backgroundAction,
        actionId: actionId,
        input: input,
      ),
    );
  }

  /// Stops listening. Call it in `tearDown`.
  Future<void> dispose() => notiflow.dispose();

  static Future<void> _settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}
