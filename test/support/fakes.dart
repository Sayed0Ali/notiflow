import 'dart:async';

import 'package:notiflow/notiflow.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';
import 'package:notiflow/src/platform/timezone_gateway.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class FakeMessaging implements MessagingGateway {
  final onMessageController = StreamController<KitRemoteMessage>.broadcast();
  final openedController = StreamController<KitRemoteMessage>.broadcast();
  final registeredController = StreamController<String>.broadcast();
  KitRemoteMessage? initialMessage;
  NotificationPermission status = NotificationPermission.notDetermined;
  NotificationPermission answer = NotificationPermission.granted;
  String? apns = 'apns';
  int registerCalls = 0;
  bool backgroundHandlerRegistered = false;
  final subscribed = <String>[];
  final unsubscribed = <String>[];

  @override
  void registerBackgroundHandler() => backgroundHandlerRegistered = true;

  @override
  Stream<KitRemoteMessage> get onMessage => onMessageController.stream;

  @override
  Stream<KitRemoteMessage> get onMessageOpenedApp => openedController.stream;

  @override
  Stream<String> get onRegistered => registeredController.stream;

  @override
  Future<KitRemoteMessage?> getInitialMessage() async {
    final message = initialMessage;
    initialMessage = null;
    return message;
  }

  @override
  Future<void> register() async => registerCalls++;

  @override
  Future<String?> apnsToken() async => apns;

  @override
  Future<NotificationPermission> permission() async => status;

  @override
  Future<NotificationPermission> requestPermission({
    required bool provisional,
  }) async => status = answer;

  @override
  Future<void> setForegroundPresentation() async {}

  @override
  Future<void> subscribe(String topic) async => subscribed.add(topic);

  @override
  Future<void> unsubscribe(String topic) async => unsubscribed.add(topic);
}

class ScheduledCall {
  ScheduledCall(this.id, this.at, this.title, this.mode, this.repeat);

  final int id;
  final DateTime at;
  final String title;
  final ScheduleMode mode;
  final RepeatRule repeat;
}

class FakeLocal implements LocalNotificationsGateway {
  final shown = <ShowNotification>[];
  final payloads = <String>[];
  final scheduled = <ScheduledCall>[];
  final cancelled = <int>[];
  List<KitChannel> channels = [];
  LocalResponse? launch;
  bool exactAllowed = false;
  int settingsOpened = 0;
  void Function(LocalResponse)? onResponse;

  @override
  Future<void> initialize({
    required NotificationConfig config,
    required void Function(LocalResponse response) onResponse,
  }) async => this.onResponse = onResponse;

  @override
  Future<void> createChannels(List<KitChannel> channels) async =>
      this.channels = channels;

  @override
  Future<LocalResponse?> launchResponse() async => launch;

  @override
  Future<void> show(ShowNotification decision, {required String payload}) {
    shown.add(decision);
    payloads.add(payload);
    return Future.value();
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required KitChannel channel,
    required String payload,
    required ScheduleMode mode,
    required RepeatRule repeat,
  }) async => scheduled.add(ScheduledCall(id, at, title, mode, repeat));

  @override
  Future<bool> canScheduleExact() async => exactAllowed;

  @override
  Future<void> cancel(int id) async => cancelled.add(id);

  final cancelledConversations = <String>[];

  @override
  Future<void> cancelConversation(String conversation) async =>
      cancelledConversations.add(conversation);

  @override
  Future<void> openSettings() async => settingsOpened++;
}

class FakeTimeZones implements TimeZoneGateway {
  String zone = 'Africa/Cairo';

  @override
  Future<String> useDeviceZone() async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation(zone));
    return zone;
  }
}

class RecordingRouter implements NotificationRouter {
  final opened = <NotificationTap>[];

  @override
  Future<void> open(NotificationTap tap) async => opened.add(tap);
}

class FakeRegistrar implements DeviceRegistrar {
  final registered = <DeviceRegistration>[];
  final unregistered = <String>[];
  final results = <RegistrarResult>[];

  RegistrarResult _next() =>
      results.isEmpty ? const RegistrarOk() : results.removeAt(0);

  @override
  Future<RegistrarResult> register(DeviceRegistration registration) async {
    registered.add(registration);
    return _next();
  }

  @override
  Future<RegistrarResult> unregister(String installationId) async {
    unregistered.add(installationId);
    return _next();
  }
}

class RecordingObserver implements NotificationObserver {
  final events = <NotificationEvent>[];
  final logs = <String>[];

  @override
  void onEvent(NotificationEvent event) => events.add(event);

  @override
  void log(
    NotificationLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => logs.add('${level.name}: $message${error == null ? '' : ' $error'}');
}

NotificationConfig testConfig() => NotificationConfig(
  channels: const [
    KitChannel(id: 'general', name: 'General'),
    KitChannel(
      id: 'reminders',
      name: 'Reminders',
      importance: KitImportance.high,
    ),
  ],
  defaultChannelId: 'general',
  channelByType: const {'reminder': 'reminders'},
  actionsByType: const {
    'reminder': [KitAction(id: 'done', title: 'Done')],
  },
  privacy: const PrivacyDefaults(
    genericTitle: {'ar': 'سواء', 'en': 'SWAA'},
    genericBody: {'ar': 'لديك إشعار جديد', 'en': 'New notification'},
  ),
  foreground: const ForegroundPolicy(byType: {'message': ForegroundMode.inApp}),
);
