import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/platform/firebase_messaging_gateway.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';
import 'package:notiflow/src/registration/registration_sync.dart';
import 'package:notiflow/src/storage_keys.dart';

import 'support/fakes.dart';

void main() {
  late FakeMessaging messaging;
  late FakeLocal local;
  late MemoryKeyValueStore store;
  late RecordingRouter router;
  late FakeRegistrar registrar;
  late RecordingObserver observer;
  late Notiflow kit;

  Future<void> init() => kit.init(
    config: testConfig(),
    router: router,
    registrar: registrar,
    observer: observer,
    locale: 'ar',
    appVersion: '1.0.0',
    messaging: messaging,
    local: local,
    store: store,
    timeZones: FakeTimeZones(),
    platform: DevicePlatform.android,
    sleep: (_) async {},
    listenToLifecycle: false,
  );

  setUp(() {
    messaging = FakeMessaging();
    local = FakeLocal();
    store = MemoryKeyValueStore();
    router = RecordingRouter();
    registrar = FakeRegistrar();
    observer = RecordingObserver();
    kit = Notiflow.forTesting();
  });

  tearDown(() => kit.dispose());

  test('calls before init fail loudly', () {
    expect(() => kit.attachUser('u'), throwsStateError);
  });

  test('init sets up channels, the background handler and settings', () async {
    await init();
    expect(local.channels.map((c) => c.id), ['general', 'reminders']);
    expect(messaging.backgroundHandlerRegistered, isTrue);
    final saved = await BackgroundSettings.read(store);
    expect(saved!.locale, 'ar');
    expect(saved.discreet, isTrue);
  });

  test('cold-start push tap is routed once, after the app is ready', () async {
    messaging.initialMessage = const KitRemoteMessage(
      messageId: 'fcm-1',
      data: {'id': 'm1', 'type': 'booking.updated', 'route': '/bookings/1'},
    );
    await init();
    expect(router.opened, isEmpty);

    await kit.setRoutingReady(ready: true);
    expect(router.opened.single.payload.route, '/bookings/1');
    expect(router.opened.single.source, TapSource.pushLaunch);

    messaging.openedController.add(
      const KitRemoteMessage(data: {'id': 'm1', 'type': 'booking.updated'}),
    );
    await pumpEventQueue();
    expect(router.opened, hasLength(1));
  });

  test('cold-start local tap (reminder) is routed after ready', () async {
    local.launch = LocalResponse(
      payload: jsonEncode(
        const NotificationPayload(
          id: 'reminder.checkin',
          type: 'reminder',
          route: '/home',
        ).toData(),
      ),
    );
    await init();
    await kit.setRoutingReady(ready: true);
    expect(router.opened.single.source, TapSource.localLaunch);
    expect(router.opened.single.payload.route, '/home');
  });

  test('foreground: shown generic when discreet, or handed in-app', () async {
    await init();
    final inApp = <ForegroundMessage>[];
    kit.foregroundMessages.listen(inApp.add);

    messaging.onMessageController
      ..add(
        const KitRemoteMessage(
          data: {'id': 'r1', 'type': 'reminder.checkin'},
          title: 'Feeling okay?',
          hasNotification: true,
        ),
      )
      ..add(
        const KitRemoteMessage(
          data: {'id': 'c1', 'type': 'message.new'},
          title: 'Dr. Mona',
          hasNotification: true,
        ),
      );
    await pumpEventQueue();

    expect(local.shown.single.title, 'سواء');
    expect(local.shown.single.channel.id, 'reminders');
    expect(inApp.single.payload.id, 'c1');
    expect(inApp.single.mode, ForegroundMode.inApp);
  });

  test('a tap on a kit notification while running is routed', () async {
    await init();
    await kit.setRoutingReady(ready: true);
    local.onResponse!(
      LocalResponse(
        payload: jsonEncode(
          const NotificationPayload(id: 'x', type: 't', route: '/x').toData(),
        ),
        actionId: 'done',
      ),
    );
    await pumpEventQueue();
    expect(router.opened.single.actionId, 'done');
    expect(observer.events.last.kind, NotificationEventKind.actionTapped);
  });

  test('permission granted: registers with FCM, then the backend', () async {
    await init();
    expect(messaging.registerCalls, 0);

    final result = await kit.requestPermission();
    expect(result, NotificationPermission.granted);
    expect(messaging.registerCalls, 1);

    messaging.registeredController.add('fid-1');
    await pumpEventQueue();
    await kit.attachUser('u1');
    final sent = registrar.registered.last;
    expect(sent.installationId, 'fid-1');
    expect(sent.pushEnabled, isTrue);
    expect(sent.locale, 'ar');
    expect(sent.timezone, 'Africa/Cairo');
    expect(sent.appVersion, '1.0.0');

    await kit.updateDevice(locale: 'en', discreet: false);
    expect(registrar.registered.last.locale, 'en');
    expect(registrar.registered.last.discreet, isFalse);
  });

  test('init(legacyToken:) reaches the backend as replacesToken', () async {
    messaging.status = NotificationPermission.granted;
    await kit.init(
      config: testConfig(),
      router: router,
      registrar: registrar,
      legacyToken: 'old-token',
      messaging: messaging,
      local: local,
      store: store,
      timeZones: FakeTimeZones(),
      platform: DevicePlatform.android,
      sleep: (_) async {},
      listenToLifecycle: false,
    );
    messaging.registeredController.add('fid-1');
    await pumpEventQueue();
    await kit.attachUser('u1');
    expect(registrar.registered.single.installationId, 'fid-1');
    expect(registrar.registered.single.replacesToken, 'old-token');
  });

  test('an already granted permission registers at init', () async {
    messaging.status = NotificationPermission.granted;
    await init();
    expect(messaging.registerCalls, 1);
    expect(kit.permission, NotificationPermission.granted);
  });

  test('no APNs token: FCM registration waits', () async {
    messaging
      ..status = NotificationPermission.granted
      ..apns = null;
    await init();
    expect(messaging.registerCalls, 0);
    expect(observer.logs.last, contains('no APNs token'));
  });

  test('permission changes are streamed; settings can be opened', () async {
    await init();
    final changes = <NotificationPermission>[];
    kit.permissionChanges.listen(changes.add);
    messaging.answer = NotificationPermission.permanentlyDenied;
    await kit.requestPermission();
    await pumpEventQueue();
    expect(changes, [NotificationPermission.permanentlyDenied]);
    await kit.openSystemSettings();
    expect(local.settingsOpened, 1);
  });

  test(
    'topics are kept and resubscribed when the installation changes',
    () async {
      await init();
      await kit.subscribe('lang_ar');
      await kit.subscribe('general');
      await kit.unsubscribe('general');
      messaging.registeredController.add('fid-1');
      await pumpEventQueue();
      messaging.subscribed.clear();

      messaging.registeredController.add('fid-2');
      await pumpEventQueue();
      expect(messaging.subscribed, ['lang_ar']);
    },
  );

  test('buttons tapped while closed are delivered on the next run', () async {
    await recordBackgroundAction(
      store,
      payload: jsonEncode(
        const NotificationPayload(id: 'r', type: 'reminder').toData(),
      ),
      actionId: 'done',
    );
    await init();
    final action = await kit.backgroundActions.first;
    expect(action.actionId, 'done');
    expect(action.source, TapSource.backgroundAction);
    expect(await store.getStringList(StorageKeys.backgroundActions), isNull);
  });

  test('opening or clearing a conversation forgets its lines', () async {
    await init();
    Future<void> keepLine() => store.setStringList('notiflow.conv.c1', ['x']);

    await keepLine();
    messaging.openedController.add(
      const KitRemoteMessage(
        data: {'id': 'm1', 'type': 'chat', 'conversation': 'c1'},
      ),
    );
    await pumpEventQueue();
    expect(await store.getStringList('notiflow.conv.c1'), isNull);

    await keepLine();
    await kit.clearConversation('c1');
    expect(await store.getStringList('notiflow.conv.c1'), isNull);
    expect(local.cancelledConversations, ['c1']);
  });

  test('backgroundActions can be listened to more than once', () async {
    await init();
    final first = kit.backgroundActions.listen((_) {});
    await first.cancel();
    final second = kit.backgroundActions.listen((_) {});
    final third = kit.backgroundActions.listen((_) {});
    await second.cancel();
    await third.cancel();
  });

  test('reminders use generic text in discreet mode', () async {
    await init();
    await kit.reminders.schedule(
      Reminder.daily(
        id: 'mood',
        title: 'Log your mood',
        body: 'b',
        hour: 21,
        minute: 0,
      ),
    );
    expect(local.scheduled.single.title, 'سواء');
  });

  test(
    'init does not wait on backoff when the backend is unreachable',
    () async {
      await store.setString(
        RegistrationSync.pendingUnregisterKey,
        '{"installationId":"old"}',
      );
      registrar.results.addAll(List.filled(20, const RegistrarRetryLater()));
      final release = Completer<void>();
      await kit.init(
        config: testConfig(),
        router: router,
        registrar: registrar,
        messaging: messaging,
        local: local,
        store: store,
        timeZones: FakeTimeZones(),
        platform: DevicePlatform.android,
        // A real wait: never released before init returns.
        sleep: (_) => release.future,
        listenToLifecycle: false,
      );
      expect(kit.isInitialized, isTrue);
      expect(registrar.unregistered, ['old']);
      release.complete();
    },
  );

  test(
    'an unreadable stored action is skipped, not thrown out of init',
    () async {
      await store.setStringList(StorageKeys.backgroundActions, [
        'not json',
        '{"payload": 42}',
      ]);
      await init();
      expect(kit.isInitialized, isTrue);
      expect(observer.logs, contains('warning: unreadable stored action'));
    },
  );

  test('the Firebase gateway can be created before Firebase is set up', () {
    expect(FirebaseMessagingGateway.new, returnsNormally);
  });
}
