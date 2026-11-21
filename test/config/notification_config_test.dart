import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/src/config/foreground_policy.dart';
import 'package:notification_kit/src/config/notification_config.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';

const _privacy = PrivacyDefaults(
  genericTitle: {'ar': 'سواء', 'en': 'SWAA'},
  genericBody: {'ar': 'لديك إشعار جديد', 'en': 'You have a new notification'},
);

NotificationConfig _config() => NotificationConfig(
  channels: const [
    KitChannel(id: 'general', name: 'General'),
    KitChannel(id: 'messages', name: 'Messages'),
    KitChannel(
      id: 'reminders',
      name: 'Reminders',
      importance: KitImportance.high,
    ),
  ],
  defaultChannelId: 'general',
  privacy: _privacy,
  channelByType: const {'reminder': 'reminders', 'message': 'messages'},
);

void main() {
  group('NotificationConfig', () {
    test('picks the named channel, then by type prefix, then default', () {
      final config = _config();
      KitChannel pick(String type, [String? channel]) => config.channelFor(
        NotificationPayload(id: 'a', type: type, channelId: channel),
      );
      expect(pick('x', 'messages').id, 'messages');
      expect(pick('reminder.checkin').id, 'reminders');
      expect(pick('message').id, 'messages');
      expect(pick('booking.updated').id, 'general');
      expect(pick('x', 'unknown-channel').id, 'general');
    });

    test('rejects duplicate channels', () {
      expect(
        () => NotificationConfig(
          channels: const [
            KitChannel(id: 'a', name: 'A'),
            KitChannel(id: 'a', name: 'A again'),
          ],
          defaultChannelId: 'a',
          privacy: _privacy,
        ),
        throwsArgumentError,
      );
    });

    test('rejects a default or a mapping to a missing channel', () {
      expect(
        () => NotificationConfig(
          channels: const [KitChannel(id: 'a', name: 'A')],
          defaultChannelId: 'b',
          privacy: _privacy,
        ),
        throwsArgumentError,
      );
      expect(
        () => NotificationConfig(
          channels: const [KitChannel(id: 'a', name: 'A')],
          defaultChannelId: 'a',
          privacy: _privacy,
          channelByType: const {'t': 'b'},
        ),
        throwsArgumentError,
      );
    });
  });

  group('NotificationConfig JSON', () {
    test('round-trips everything the background isolate needs', () {
      final config = NotificationConfig(
        channels: const [
          KitChannel(id: 'a', name: 'A', description: 'd'),
          KitChannel(id: 'b', name: 'B', importance: KitImportance.low),
        ],
        defaultChannelId: 'a',
        privacy: _privacy,
        channelByType: const {'x': 'b'},
        actionsByType: const {
          'x': [KitAction(id: 'ok', title: 'OK', opensApp: true)],
        },
        foreground: const ForegroundPolicy(
          fallback: ForegroundMode.silent,
          byType: {'x': ForegroundMode.inApp},
        ),
        androidSmallIcon: 'ic_x',
      );
      final copy = NotificationConfig.fromJson(config.toJson());
      expect(copy.toJson(), config.toJson());
      expect(copy.categoryFor('x.y'), 'x');
      expect(copy.actionsFor('x.y').single.opensApp, isTrue);
      expect(copy.actionsFor('z'), isEmpty);
    });
  });

  group('PrivacyDefaults', () {
    test('matches the language, its base, then any text', () {
      expect(_privacy.titleFor('ar'), 'سواء');
      expect(_privacy.titleFor('ar-EG'), 'سواء');
      expect(_privacy.titleFor('en_US'), 'SWAA');
      expect(_privacy.titleFor('fr'), 'سواء');
      expect(
        const PrivacyDefaults(genericTitle: {}, genericBody: {}).bodyFor('en'),
        isEmpty,
      );
    });
  });

  group('ForegroundPolicy', () {
    const policy = ForegroundPolicy(
      fallback: ForegroundMode.silent,
      byType: {
        'message': ForegroundMode.inApp,
        'message.system': ForegroundMode.show,
      },
    );

    test('exact type, then the longest prefix, then the fallback', () {
      expect(policy.modeFor('message.system'), ForegroundMode.show);
      expect(policy.modeFor('message.system.x'), ForegroundMode.show);
      expect(policy.modeFor('message.new'), ForegroundMode.inApp);
      expect(policy.modeFor('messages'), ForegroundMode.silent);
      expect(policy.modeFor('reminder'), ForegroundMode.silent);
    });
  });
}
