import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';

void main() {
  test('settings saved by 0.1.0 still load in the background isolate', () {
    // NotificationConfig.toJson() as 0.1.0 wrote it: no stylesByType,
    // selfName, sounds or reply fields.
    final config = NotificationConfig.fromJson({
      'channels': [
        {
          'id': 'general',
          'name': 'General',
          'description': null,
          'importance': 'normal',
        },
      ],
      'defaultChannelId': 'general',
      'channelByType': <String, Object?>{},
      'actionsByType': {
        'reminder': [
          {
            'id': 'done',
            'title': 'Done',
            'opensApp': false,
            'destructive': false,
          },
        ],
      },
      'foreground': {'fallback': 'show', 'byType': <String, Object?>{}},
      'privacy': {
        'level': 'private',
        'genericTitle': {'en': 'App'},
        'genericBody': {'en': 'New'},
      },
      'androidSmallIcon': 'ic_stat_notify',
    });
    expect(config.styleFor('chat'), KitStyle.auto);
    expect(config.selfName, 'You');
    expect(config.channels.single.sound, isNull);
    expect(config.actionsFor('reminder').single.reply, isFalse);
  });
}
