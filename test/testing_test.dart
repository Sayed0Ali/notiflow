import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow/testing.dart';

import 'display/conversation_test.dart' show chatConfig, chatData;
import 'support/fakes.dart' show FakeRegistrar, RecordingRouter, testConfig;

void main() {
  late RecordingRouter router;
  late NotiflowTester tester;

  setUp(() => router = RecordingRouter());
  tearDown(() => tester.dispose());

  test('a tapped push reaches the router once the gate opens', () async {
    tester = await NotiflowTester.start(config: testConfig(), router: router);
    await tester.tapPush({'id': 'm1', 'type': 'booking', 'route': '/b/1'});
    expect(router.opened, isEmpty);

    await tester.notiflow.setRoutingReady(ready: true);
    expect(router.opened.single.payload.route, '/b/1');
  });

  test('the push that launched the app is routed', () async {
    tester = await NotiflowTester.start(
      config: testConfig(),
      router: router,
      launchedFrom: {'id': 'm1', 'type': 'booking', 'route': '/b/1'},
    );
    await tester.notiflow.setRoutingReady(ready: true);
    expect(router.opened.single.source, TapSource.pushLaunch);
  });

  test('foreground pushes follow the policy', () async {
    tester = await NotiflowTester.start(config: testConfig(), router: router);
    final forwarded = <ForegroundMessage>[];
    tester.notiflow.foregroundMessages.listen(forwarded.add);

    await tester.receivePush({'id': 'a', 'type': 'reminder'}, title: 'Hi');
    await tester.receivePush({'id': 'b', 'type': 'message'}, title: 'Yo');
    expect(tester.shown.single.title, 'Hi');
    expect(tester.shown.single.channelId, 'reminders');
    expect(forwarded.single.mode, ForegroundMode.inApp);
  });

  test('registration reaches the registrar', () async {
    final registrar = FakeRegistrar();
    tester = await NotiflowTester.start(
      config: testConfig(),
      router: router,
      registrar: registrar,
    );
    await tester.completeRegistration('fid-1');
    await tester.notiflow.attachUser('u1');
    expect(registrar.registered.single.installationId, 'fid-1');
  });

  test('a chat shows its lines, and a reply carries the text', () async {
    tester = await NotiflowTester.start(config: chatConfig(), router: router);
    await tester.receivePush(chatData('m1'), title: 'Mona', body: 'Hi');
    await tester.receivePush(chatData('m2'), title: 'Mona', body: 'There?');
    expect(tester.shown.last.style, KitStyle.messaging);
    expect(tester.shown.last.conversationLines, ['Hi', 'There?']);
    expect(tester.shown.last.actionIds, ['reply']);

    await tester.notiflow.setRoutingReady(ready: true);
    await tester.tapShown(actionId: 'reply', input: 'Coming');
    expect(router.opened.single.input, 'Coming');
  });

  test('runBackgroundHandler builds the background tap', () async {
    tester = await NotiflowTester.start(config: testConfig(), router: router);
    NotificationTap? got;
    await NotiflowTester.runBackgroundHandler(
      (tap) async => got = tap,
      data: chatData('m1'),
      actionId: 'reply',
      input: 'Ok',
    );
    expect(got!.input, 'Ok');
    expect(got!.source, TapSource.backgroundAction);
  });
}
