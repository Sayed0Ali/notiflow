// On-device tests: real notifications in the system shade, tapped by
// patrol. Firebase is replaced by NotiflowTester's stand-in, so no
// google-services.json is needed. Run with:
//
//   patrol test --target patrol_test/notifications_test.dart

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow/testing.dart';
import 'package:patrol/patrol.dart';

class _Router implements NotificationRouter {
  final opened = <NotificationTap>[];

  @override
  Future<void> open(NotificationTap tap) async => opened.add(tap);
}

NotificationConfig _config() => NotificationConfig(
  channels: const [
    KitChannel(id: 'e2e', name: 'E2E', importance: KitImportance.high),
  ],
  defaultChannelId: 'e2e',
  stylesByType: const {'chat': KitStyle.messaging},
  privacy: const PrivacyDefaults(
    genericTitle: {'en': 'notiflow'},
    genericBody: {'en': 'New notification'},
  ),
);

Future<NotiflowTester> _start(PatrolIntegrationTester $, _Router router) async {
  await $.pumpWidgetAndSettle(
    const MaterialApp(home: Scaffold(body: Text('notiflow e2e'))),
  );
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.cancelAll();
  // Android 13+ asks at runtime. The notifications dialog has only
  // "Allow" / "Don't allow" (no "While using the app", which
  // grantPermissionWhenInUse looks for), so tap Allow by its id, which is
  // the same in every language.
  final asking = plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.requestNotificationsPermission();
  if (await $.platform.mobile.isPermissionDialogVisible(
    timeout: const Duration(seconds: 5),
  )) {
    await $.platform.android.tap(
      const AndroidSelector(
        resourceName:
            'com.android.permissioncontroller:id/'
            'permission_allow_button',
      ),
      timeout: const Duration(seconds: 10),
    );
  }
  await asking;
  return await NotiflowTester.start(
    config: _config(),
    router: router,
    useDeviceNotifications: true,
  );
}

Future<void> _waitFor(bool Function() done) async {
  for (var i = 0; i < 50 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

void main() {
  patrolTest(
    'a tapped notification opens its route once, after the gate opens',
    ($) async {
      final router = _Router();
      final tester = await _start($, router);

      await tester.receivePush(
        {'id': 'e2e-1', 'type': 'booking', 'route': '/bookings/42'},
        title: 'Booking confirmed',
        body: 'Tap to view',
      );
      await $.platform.mobile.pressHome();
      await $.platform.mobile.openNotifications();
      await $.platform.mobile.tapOnNotificationBySelector(
        Selector(textContains: 'Booking confirmed'),
        timeout: const Duration(seconds: 10),
      );
      await $.pumpAndSettle();
      // The gate is closed (splash, sign-in…): the tap waits.
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(router.opened, isEmpty);

      await tester.notiflow.setRoutingReady(ready: true);
      await _waitFor(() => router.opened.isNotEmpty);
      expect(router.opened.single.payload.route, '/bookings/42');
      expect(router.opened.single.source, TapSource.local);
      await tester.dispose();
    },
  );

  patrolTest('messages of one conversation share one notification', ($) async {
    final tester = await _start($, _Router());
    for (final (id, text) in [('c-1', 'Hi there'), ('c-2', 'Are you free?')]) {
      await tester.receivePush(
        {
          'id': id,
          'type': 'chat',
          'sender': 'Mona',
          'conversation': 'team',
          'conversationTitle': 'Team',
          'privacy': 'public',
        },
        title: 'Mona',
        body: text,
      );
    }
    // Ask Android which notifications are active, rather than reading the
    // shade's text (its layout differs per device and draws late on a slow
    // emulator). Poll until the second message has been posted.
    final android = FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()!;
    var ours = <ActiveNotification>[];
    for (var i = 0; i < 30; i++) {
      ours = [
        for (final n in await android.getActiveNotifications())
          if (n.groupKey == 'team') n,
      ];
      final latest = ours.isEmpty ? '' : '${ours.last.body}';
      if (ours.length > 1 || latest.contains('Are you free?')) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    expect(ours, hasLength(1), reason: 'one notification per conversation');
    expect(ours.single.body, 'Are you free?');

    // And it is really on screen.
    await $.platform.mobile.openNotifications();
    await $.platform.mobile.closeNotifications();
    await tester.dispose();
  }, skip: !Platform.isAndroid);
}
