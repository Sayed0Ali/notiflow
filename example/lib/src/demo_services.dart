import 'package:flutter/material.dart';
import 'package:notiflow/notiflow.dart';

/// Lines shown in the log panel of the demo page.
final ValueNotifier<List<String>> demoLog = ValueNotifier(const []);

void addLog(String line) {
  final time = TimeOfDay.now();
  final stamp =
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
  demoLog.value = ['$stamp  $line', ...demoLog.value.take(199)];
}

/// The demo's configuration: three channels, three foreground modes and
/// two buttons on `demo.actions` messages.
NotificationConfig buildConfig() => NotificationConfig(
  channels: const [
    KitChannel(id: 'general', name: 'General'),
    KitChannel(
      id: 'reminders',
      name: 'Reminders',
      description: 'Daily and weekly reminders',
      importance: KitImportance.high,
    ),
    KitChannel(
      id: 'messages',
      name: 'Messages',
      importance: KitImportance.high,
    ),
  ],
  defaultChannelId: 'general',
  channelByType: const {
    'reminder': 'reminders',
    'demo.inapp': 'messages',
    'demo.chat': 'messages',
  },
  // Chat messages stack in one notification per conversation.
  stylesByType: const {'demo.chat': KitStyle.messaging},
  actionsByType: const {
    'demo.actions': [
      KitAction(id: 'open', title: 'Open', opensApp: true),
      KitAction(id: 'done', title: 'Mark done'),
    ],
    'demo.chat': [
      KitAction.reply(id: 'reply', title: 'Reply', placeholder: 'Message'),
    ],
  },
  foreground: const ForegroundPolicy(
    byType: {
      'demo.inapp': ForegroundMode.inApp,
      'demo.silent': ForegroundMode.silent,
    },
  ),
  privacy: const PrivacyDefaults(
    genericTitle: {'en': 'Notiflow demo', 'ar': 'تجربة Notiflow'},
    genericBody: {'en': 'You have a new notification', 'ar': 'لديك إشعار جديد'},
  ),
);

/// Opens taps with the app's navigator. Any router works the same way:
/// map `tap.payload.route` to a screen.
class DemoRouter implements NotificationRouter {
  DemoRouter(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Future<void> open(NotificationTap tap) async {
    addLog('routed ${tap.payload.type} (${tap.source.name})');
    await navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => TapDetailsPage(tap: tap)),
    );
  }
}

/// Stands in for a backend: logs what a real registrar would send.
class LoggingRegistrar implements DeviceRegistrar {
  @override
  Future<RegistrarResult> register(DeviceRegistration registration) async {
    addLog(
      'PUT /devices/${registration.installationId} '
      '${registration.toJson()}',
    );
    return const RegistrarOk();
  }

  @override
  Future<RegistrarResult> unregister(String installationId) async {
    addLog('DELETE /devices/$installationId');
    return const RegistrarOk();
  }
}

/// Sends the kit's events and logs to the log panel and the console.
class LoggingObserver implements NotificationObserver {
  @override
  void onEvent(NotificationEvent event) => addLog('$event');

  @override
  void log(
    NotificationLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    addLog('[${level.name}] $message${error == null ? '' : ': $error'}');
    debugPrint('notiflow ${level.name}: $message ${error ?? ''}');
  }
}

class TapDetailsPage extends StatelessWidget {
  const TapDetailsPage({required this.tap, super.key});

  final NotificationTap tap;

  @override
  Widget build(BuildContext context) {
    final payload = tap.payload;
    return Scaffold(
      appBar: AppBar(title: const Text('Opened from a notification')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(title: const Text('Type'), subtitle: Text(payload.type)),
          ListTile(title: const Text('Id'), subtitle: Text(payload.id)),
          ListTile(
            title: const Text('Route'),
            subtitle: Text(payload.route ?? '(none)'),
          ),
          ListTile(
            title: const Text('Source'),
            subtitle: Text(tap.source.name),
          ),
          ListTile(
            title: const Text('Button'),
            subtitle: Text(tap.actionId ?? '(the notification itself)'),
          ),
          ListTile(
            title: const Text('Params'),
            subtitle: Text('${payload.params}'),
          ),
        ],
      ),
    );
  }
}

/// Runs buttons tapped without opening the app, in a background isolate
/// (no app state here). A real app would send the reply to its API.
@pragma('vm:entry-point')
Future<void> demoBackgroundHandler(NotificationTap tap) async {
  debugPrint(
    'notiflow demo: ${tap.actionId} on ${tap.payload.type}'
    '${tap.input == null ? '' : ': "${tap.input}"'}',
  );
}
