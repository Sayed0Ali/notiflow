import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/src/config/foreground_policy.dart';
import 'package:notification_kit/src/config/notification_config.dart';
import 'package:notification_kit/src/display/display_decider.dart';
import 'package:notification_kit/src/display/local_id.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';

final _now = DateTime.utc(2026, 11, 21, 12);

final _decider = DisplayDecider(
  NotificationConfig(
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
    foreground: const ForegroundPolicy(
      byType: {'message': ForegroundMode.inApp, 'sync': ForegroundMode.silent},
    ),
  ),
);

DisplayDecision _decide(
  NotificationPayload payload, {
  bool inForeground = true,
  bool shownBySystem = false,
  bool isNew = true,
  bool discreet = true,
  String locale = 'ar',
}) => _decider.decide(
  payload,
  inForeground: inForeground,
  shownBySystem: shownBySystem,
  isNew: isNew,
  discreet: discreet,
  now: _now,
  locale: locale,
);

NotificationPayload _payload({
  String type = 'reminder.checkin',
  PrivacyLevel? privacy,
  NotificationPriority? priority,
  String? collapseKey,
  DateTime? expiresAt,
}) => NotificationPayload(
  id: 'm-1',
  type: type,
  privacy: privacy,
  priority: priority,
  title: 'Check in',
  body: 'How are you today?',
  collapseKey: collapseKey,
  expiresAt: expiresAt,
);

void main() {
  group('DisplayDecider', () {
    test('a duplicate is dropped before anything else', () {
      final decision = _decide(_payload(), isNew: false, shownBySystem: true);
      expect((decision as Drop).reason, DropReason.duplicate);
    });

    test('an expired message is dropped', () {
      final decision = _decide(_payload(expiresAt: _now));
      expect((decision as Drop).reason, DropReason.expired);
    });

    test('a message the OS displayed is left alone', () {
      expect(
        _decide(_payload(), inForeground: false, shownBySystem: true),
        isA<LeftToSystem>(),
      );
    });

    test('discreet: private messages show the generic text', () {
      final decision = _decide(_payload()) as ShowNotification;
      expect(decision.channel.id, 'reminders');
      expect(decision.importance, KitImportance.high);
      expect(decision.privacy, PrivacyLevel.private);
      expect(decision.title, 'سواء');
      expect(decision.body, 'لديك إشعار جديد');
      expect(decision.localId, localNotificationId('m-1'));
    });

    test('not discreet: private messages keep their text', () {
      final decision = _decide(_payload(), discreet: false) as ShowNotification;
      expect(decision.title, 'Check in');
      expect(decision.privacy, PrivacyLevel.private);
    });

    test('public messages keep their text even in discreet mode', () {
      final decision =
          _decide(_payload(privacy: PrivacyLevel.public)) as ShowNotification;
      expect(decision.title, 'Check in');
      expect(decision.body, 'How are you today?');
    });

    test('actions and the iOS category come from the type', () {
      final decision =
          _decide(_payload(type: 'reminder.daily')) as ShowNotification;
      expect(decision.actions.single.id, 'done');
      expect(decision.category, 'reminder');
    });

    test('the payload priority overrides the channel importance', () {
      final decision =
          _decide(_payload(priority: NotificationPriority.low))
              as ShowNotification;
      expect(decision.importance, KitImportance.low);
    });

    test('the collapse key sets the notification id', () {
      final decision =
          _decide(_payload(collapseKey: 'checkin-today')) as ShowNotification;
      expect(decision.localId, localNotificationId('checkin-today'));
    });

    test('foreground inApp and silent types go to the app', () {
      final inApp = _decide(_payload(type: 'message.new')) as ForwardToApp;
      final silent = _decide(_payload(type: 'sync.profile')) as ForwardToApp;
      expect(inApp.mode, ForegroundMode.inApp);
      expect(silent.mode, ForegroundMode.silent);
    });

    test('secret messages are never shown, only forwarded', () {
      final decision =
          _decide(_payload(privacy: PrivacyLevel.secret)) as ForwardToApp;
      expect(decision.mode, ForegroundMode.silent);
    });

    test('a message with no text is forwarded silently', () {
      final decision =
          _decide(const NotificationPayload(id: 'a', type: 'reminder'))
              as ForwardToApp;
      expect(decision.mode, ForegroundMode.silent);
    });

    test('background data with text is shown, whatever the policy', () {
      expect(
        _decide(_payload(type: 'message.new'), inForeground: false),
        isA<ShowNotification>(),
      );
    });

    test('background secret or textless data is dropped', () {
      final secret = _decide(
        _payload(privacy: PrivacyLevel.secret),
        inForeground: false,
      );
      final noText = _decide(
        const NotificationPayload(id: 'a', type: 't'),
        inForeground: false,
      );
      expect((secret as Drop).reason, DropReason.policySilent);
      expect((noText as Drop).reason, DropReason.policySilent);
    });

    test('generic text follows the locale', () {
      final decision = _decide(_payload(), locale: 'en-GB') as ShowNotification;
      expect(decision.title, 'SWAA');
    });
  });
}
