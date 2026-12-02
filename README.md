# notiflow

Push and local notifications for Flutter, from the app to the server.
notiflow is the glue code every app ends up writing around
`firebase_messaging` and `flutter_local_notifications`, written once,
with unit tests and on-device tests (patrol) that tap real notifications
on an Android emulator.

## What it does for you

| You need | notiflow does it |
| --- | --- |
| A tap on a notification opens the right screen | Even from a killed app, it waits until your app is ready (splash done, user known, app unlocked). Each tap is routed exactly once. |
| Pushes while the app is open | You choose per message type: a system notification, your own in-app banner, or a silent data refresh. Same behaviour on Android and iOS. |
| Chat notifications | Messages of one conversation stack in one notification with their senders, and a Reply button works without opening the app. [More](doc/guide.md#conversations-and-replies) |
| Your backend knows each device | It registers the device with your API, with retries, account switching, sign-out and a weekly refresh. You write one small class. |
| A move off the deprecated FCM tokens | It's built on the new Installation ID API (`firebase_messaging` 17), and existing apps can switch without double notifications. See the [migration guide](doc/migrating-from-tokens.md). |
| Background messages | The background handler is already written. A malformed push never crashes the app. Your own handler can run button taps and replies in the background. |
| Privacy on the lock screen | In discreet mode, private messages show generic text. |
| Custom sounds, time-sensitive alerts, grouping | Per channel, on both platforms. |
| Local reminders | Daily, weekly or one-off, in local time. They survive reboots and time-zone changes. |
| Tests for your notification code | `package:notiflow/testing.dart` simulates pushes, taps and replies without Firebase or a device. [More](doc/guide.md#testing-your-app) |
| A setup that's easy to get wrong | `dart run notiflow:doctor` checks the manifest, Gradle, icons, Info.plist, AppDelegate and entitlements, and tells you the fix. |
| The server side | [`notiflow-server`](server/node/) (Node) builds the messages, sends in batches, cleans up dead devices and accepts registrations. |

It works with any router, state management or DI.

## Install

```yaml
dependencies:
  notiflow: ^0.2.0
  firebase_core: ^5.2.0
```

Requires Flutter 3.44+, Android minSdk 24 / compileSdk 37, and iOS 15. The
Android and iOS project setup is a one-time checklist in the
[full guide](doc/guide.md#android-setup).
Then run `dart run notiflow:doctor` to check it.

## Quick start

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await Notiflow.instance.init(
    config: NotificationConfig(
      channels: const [KitChannel(id: 'general', name: 'General')],
      defaultChannelId: 'general',
      foreground: const ForegroundPolicy(
        byType: {'chat': ForegroundMode.inApp, 'sync': ForegroundMode.silent},
      ),
      privacy: const PrivacyDefaults(   // lock-screen text in discreet mode
        genericTitle: {'en': 'MyApp'},
        genericBody: {'en': 'You have a new notification'},
      ),
    ),
    router: MyRouter(),          // opens the screen for a tap
    registrar: MyRegistrar(),    // optional: sends the device to your API
  );
  runApp(const MyApp());
}
```

Then, from wherever your app state lives:

```dart
final notiflow = Notiflow.instance;

await notiflow.requestPermission();               // at a moment that explains why
await notiflow.attachUser(user.id);               // after sign-in
await notiflow.setRoutingReady(ready: true);      // first screen is ready for taps
notiflow.foregroundMessages.listen(showBanner);   // in-app and silent messages
await notiflow.detachUser();                      // on sign-out
```

## Connect your app

You implement up to three small interfaces:

```dart
class MyRouter implements NotificationRouter {
  @override
  Future<void> open(NotificationTap tap) async =>
      router.push(tap.payload.route ?? '/');
}

class MyRegistrar implements DeviceRegistrar {
  @override
  Future<RegistrarResult> register(DeviceRegistration d) async {
    await api.put('/devices/${d.installationId}', d.toJson());
    return const RegistrarOk(); // or RegistrarRetryLater() when offline
  }

  @override
  Future<RegistrarResult> unregister(String installationId) async {
    await api.delete('/devices/$installationId');
    return const RegistrarOk();
  }
}
```

`NotificationObserver` is the third one, and it's optional. It gets events
and logs for your analytics. Events never include message text.

## Send a push

Send to the device's Installation ID with firebase-admin ≥ 14.1. Put these
keys in `data`:

```ts
await getMessaging().send({
  fid: device.installationId,
  notification: { title: 'New booking', body: 'Tap to view' },
  data: { v: '1', id: crypto.randomUUID(), type: 'booking.new', route: '/bookings/42' },
});
```

`type` picks the channel, the foreground behaviour, the style and the
buttons. `id` makes sure the message is shown and routed once.

On Node, [`notiflow-server`](server/node/) builds these messages for you, in
each device's language and with its privacy settings, sends them in batches
and reports dead devices. The full schema and backend rules are in the
[guide](doc/guide.md#sending-from-a-backend).

## Docs

- [Full guide](doc/guide.md): setup, configuration, chat and replies,
  reminders, testing, doctor, troubleshooting, platform limits
- [Migrating from FCM tokens](doc/migrating-from-tokens.md)
- [Arabic quick start](doc/README.ar.md)
- [Architecture](doc/architecture.md) and [decisions](doc/adr/)
- [Example app](example/)
- [Testing on a device](doc/testing-on-device.md)

## License

MIT
