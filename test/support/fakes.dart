import 'package:notiflow/notiflow.dart';

export 'package:notiflow/src/testing/fake_gateways.dart';
export 'package:notiflow/src/testing/memory_key_value_store.dart';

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
