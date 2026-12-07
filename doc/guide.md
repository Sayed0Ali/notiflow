# notiflow: full guide

Everything about setup, configuration and the backend. For the short
version, see the [README](../README.md).

---

## Contents

1. [Install](#install)
2. [Firebase project](#firebase-project)
3. [Android setup](#android-setup)
4. [iOS setup](#ios-setup)
5. [Initialise](#initialise)
6. [Connect your app](#connect-your-app)
7. [Payload schema v1](#payload-schema-v1)
8. [Sending from a backend](#sending-from-a-backend)
9. [Reminders](#reminders)
10. [Conversations and replies](#conversations-and-replies)
11. [Sounds and time-sensitive alerts](#sounds-and-time-sensitive-alerts)
12. [Testing your app](#testing-your-app)
13. [Doctor](#doctor)
14. [Server package](#server-package)
15. [Troubleshooting](#troubleshooting)
16. [Known platform limits](#known-platform-limits)
17. [Example app](#example-app)

---

## Install

From pub.dev:

```yaml
dependencies:
  notiflow: ^0.2.1
  firebase_core: ^5.2.0
```

Or from git, pinned to a tag:

```yaml
dependencies:
  notiflow:
    git:
      url: https://github.com/Sayed0Ali/notiflow.git
      ref: v0.2.1
```

Requirements: Flutter 3.44 or later (Dart 3.12), Android minSdk 24 and
compileSdk 37, iOS 15.

## Firebase project

1. Create a Firebase project and register your Android app (package name)
   and iOS app (bundle id).
2. From your app folder, run FlutterFire. It opens a browser login.

   ```sh
   npm i -g firebase-tools
   firebase login
   dart pub global activate flutterfire_cli
   flutterfire configure --platforms=android,ios
   ```

   Or download `google-services.json` into `android/app/` and
   `GoogleService-Info.plist` into `ios/Runner/` yourself.
3. iOS only: in the Apple Developer portal, create an **APNs auth key
   (.p8)**, then upload it in Firebase → Project settings → Cloud
   Messaging.
4. Backend only: Firebase → Project settings → Service accounts → Generate
   key. Keep this file secret and never commit it.

## Android setup

**`android/settings.gradle.kts`**

```kotlin
plugins {
    id("com.android.application") version "9.1.1" apply false
    id("com.google.gms.google-services") version "4.4.4" apply false
    // ...
}
```

**`android/app/build.gradle.kts`**

```kotlin
plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    compileSdk = 37                       // flutter_local_notifications 23
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    defaultConfig {
        minSdk = maxOf(24, flutter.minSdkVersion) // firebase_messaging 17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
```

**`android/app/src/main/AndroidManifest.xml`**

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>

    <application ...>
        <!-- Register by Firebase Installation ID; nothing before you ask. -->
        <meta-data android:name="firebase_messaging_installation_id_enabled" android:value="true" />
        <meta-data android:name="firebase_messaging_auto_init_enabled" android:value="false" />
        <meta-data android:name="firebase_analytics_collection_enabled" android:value="false" />

        <!-- Used by the OS for notification messages while the app is in the background. -->
        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="general" />
        <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat_notify" />

        <!-- flutter_local_notifications: reminders, reboot, buttons. -->
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />
    </application>
</manifest>
```

**Status-bar icon.** Add `res/drawable/ic_stat_notify` (white on
transparent; Android ignores colours) and keep it from R8 with
`res/raw/keep.xml`:

```xml
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_stat_notify" />
```

If your icon has another name, pass it as
`NotificationConfig(androidSmallIcon: ...)`.

Notes:

- The **default channel id** in the manifest must be one of your
  `NotificationConfig.channels`.
- Do **not** add `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM` unless you
  really need exact reminders (see [Reminders](#reminders)).
- After a build, check the **merged** manifest
  (`build/app/intermediates/merged_manifests/`). It must still contain
  `firebase_messaging_installation_id_enabled=true`.

## iOS setup

These steps need a Mac with Xcode.

1. **Signing & Capabilities** on Runner: add *Push Notifications*, and
   *Background Modes* with *Remote notifications* and *Background fetch*.
2. **`ios/Runner/Info.plist`**:

   ```xml
   <key>FirebaseMessagingInstallationIdEnabled</key>
   <true/>
   <key>FirebaseMessagingAutoInitEnabled</key>
   <false/>
   <key>UIBackgroundModes</key>
   <array>
       <string>fetch</string>
       <string>remote-notification</string>
   </array>
   ```

   Leave method swizzling on. Do not add
   `FirebaseAppDelegateProxyEnabled = NO`.
3. **`ios/Runner/AppDelegate.swift`**, for an app on the UIScene lifecycle
   (the Flutter 3.38+ template):

   ```swift
   import Flutter
   import UIKit
   import firebase_messaging
   import flutter_local_notifications

   @main
   @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
     override func application(
       _ application: UIApplication,
       didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
     ) -> Bool {
       // UIScene registers plugins after this returns; Apple needs the
       // notification delegate before. This line must stay here.
       FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
       return super.application(application, didFinishLaunchingWithOptions: launchOptions)
     }

     func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
       // Lets notification buttons run Dart in the background.
       FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
         GeneratedPluginRegistrant.register(with: registry)
       }
       GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
     }
   }
   ```

4. **Notification Service Extension** (for images in pushes, and FCM
   delivery data):
   - Xcode → File → New → Target → *Notification Service Extension*, named
     `NotificationService`, deployment target iOS 15.0.
   - Add the `FirebaseMessaging` product (Swift Package
     `firebase-ios-sdk`) to the extension target.
   - Replace `NotificationService.swift`:

     ```swift
     import UserNotifications
     import FirebaseMessaging

     class NotificationService: UNNotificationServiceExtension {
       var contentHandler: ((UNNotificationContent) -> Void)?
       var bestAttempt: UNMutableNotificationContent?

       override func didReceive(
         _ request: UNNotificationRequest,
         withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
       ) {
         self.contentHandler = contentHandler
         bestAttempt = request.content.mutableCopy() as? UNMutableNotificationContent
         guard let bestAttempt else { return contentHandler(request.content) }
         Messaging.serviceExtension()
           .populateNotificationContent(bestAttempt, withContentHandler: contentHandler)
       }

       override func serviceExtensionTimeWillExpire() {
         if let contentHandler, let bestAttempt { contentHandler(bestAttempt) }
       }
     }
     ```

   - If Xcode reports a build cycle, move *Embed Foundation Extensions*
     above *Thin Binary* and the run-script phases in Runner's Build Phases.
   - The server sends `mutable-content: 1` when a message has an image.
5. Test push on a **real iPhone**. The simulator is fine for UI, but it
   isn't reliable for APNs.

## Initialise

Call Firebase first, then `Notiflow.instance.init`, both before
`runApp`. That way a tap that launched the app is caught.

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await Notiflow.instance.init(
    config: notificationConfig(),     // channels, policy, privacy texts
    router: MyNotificationRouter(),   // opens taps
    registrar: MyDeviceRegistrar(),   // optional: your backend
    observer: MyObserver(),           // optional: logs + analytics events
    locale: 'en',
    discreet: true,
    appVersion: '1.4.0',
  );
  runApp(const MyApp());
}
```

`init` doesn't ask for permission and doesn't register with FCM until
permission is granted. The background handler is registered for you.

### Configuration

```dart
NotificationConfig notificationConfig() => NotificationConfig(
  channels: const [
    KitChannel(id: 'general', name: 'General'),
    KitChannel(id: 'reminders', name: 'Reminders', importance: KitImportance.high),
    KitChannel(id: 'messages', name: 'Messages', importance: KitImportance.high),
  ],
  defaultChannelId: 'general',
  channelByType: const {'reminder': 'reminders', 'message': 'messages'},
  foreground: const ForegroundPolicy(
    fallback: ForegroundMode.show,
    byType: {'message': ForegroundMode.inApp, 'sync': ForegroundMode.silent},
  ),
  actionsByType: const {
    'booking.request': [
      KitAction(id: 'accept', title: 'Accept'),               // handled in background
      KitAction(id: 'view', title: 'View', opensApp: true),   // routed like a tap
    ],
  },
  privacy: const PrivacyDefaults(
    genericTitle: {'en': 'MyApp', 'ar': 'تطبيقي'},
    genericBody: {'en': 'You have a new notification', 'ar': 'لديك إشعار جديد'},
  ),
);
```

- Type keys match **exactly or as a dotted prefix**: `message` covers
  `message.new`.
- Channel names show in system settings, so pass localized names. When the
  language changes, call `updateConfig` with the new names.
- The `actionsByType` key is also the iOS category id. The server sends it
  as `aps.category`.

## Connect your app

| You implement | What it does | Typical implementation |
| --- | --- | --- |
| `NotificationRouter.open(tap)` | Opens the screen for a tap. Called once per tap, only after `setRoutingReady(true)`. | `go_router.push(tap.payload.route)`, `Navigator.pushNamed`, your deep-link handler |
| `DeviceRegistrar.register / unregister` | Sends the installation to your backend. Returns `RegistrarOk`, `RegistrarRetryLater(after:)` or `RegistrarRejected`. | `PUT` / `DELETE /users/me/devices/:installationId` |
| `NotificationObserver` | Gets events (`received`, `displayed`, `opened`, `actionTapped`, `dropped`) and logs. Events carry ids and types, never message text. | Your logger, plus an analytics service |

Then call the kit from wherever your state lives (BLoC, Riverpod, Provider,
plain `setState`):

```dart
final kit = Notiflow.instance;

// Routing gate: open it when the first screen can be replaced.
await kit.setRoutingReady(ready: splashDone && sessionKnown && unlocked);

// Session.
await kit.attachUser(user.id);   // signed in / session restored
await kit.detachUser();          // signed out or guest (topics keep working)

// Settings.
await kit.updateDevice(locale: 'ar');      // server writes in this language
await kit.updateDevice(discreet: false);   // full text on the lock screen
await kit.updateConfig(localizedConfig);   // channel names in the new language

// Topics (kept across Installation ID changes).
await kit.subscribe('lang_ar');
await kit.unsubscribe('lang_en');

// Permission: ask at a moment that explains why, never at launch.
final result = await kit.requestPermission();
if (result == NotificationPermission.permanentlyDenied) {
  await kit.openSystemSettings();
}
kit.permissionChanges.listen(...);          // also changes made in Settings

// Foreground messages the policy hands to the app.
kit.foregroundMessages.listen((m) {
  if (m.mode == ForegroundMode.inApp) showBanner(m.payload);
  if (m.mode == ForegroundMode.silent) refresh(m.payload.type);
});

// Buttons tapped without opening the app (when no backgroundHandler ran them).
kit.backgroundActions.listen((tap) => handle(tap.actionId, tap.payload));

// Back online: retry a failed device sync now.
await kit.retryPendingSync();
```

**Router example (go_router):**

```dart
class GoRouterNotificationRouter implements NotificationRouter {
  GoRouterNotificationRouter(this._router);
  final GoRouter _router;

  @override
  Future<void> open(NotificationTap tap) async {
    final route = tap.payload.route;
    // Validate: only open paths your app knows.
    if (route != null && route.startsWith('/')) {
      _router.push(route);
    } else {
      _router.go('/');
    }
  }
}
```

**How the routing gate works.** The gate starts closed and holds one tap;
if more taps arrive, the latest wins. When you open the gate, the held tap
is delivered once. Close the gate while App Lock covers the app. Taps then
wait until you open it again.

## Payload schema v1

FCM data carries strings only. Put these keys in the message's `data`. The
parser never throws: bad values are dropped with a warning, and unknown
keys are kept in `payload.extras`.

| Key | Required | Meaning |
| --- | --- | --- |
| `v` | yes | Schema version, `"1"`. Missing is read as 1; a newer version is parsed best effort. |
| `id` | yes | Unique message id (UUID): the de-dup key and the local notification id. Missing → FCM `messageId`. |
| `type` | yes | App-defined, dot-separated (`reminder.checkin`, `booking.updated`, `message.new`). Drives channel, policy and buttons. |
| `route` | no | Deep link to open on tap (`/bookings/123`). Your router validates it. |
| `params` | no | JSON object of strings, for the route or the screen. |
| `channel` | no | Android channel id. Default: from `type`, then `defaultChannelId`. |
| `priority` | no | `high` / `normal` (or `default`) / `low`. |
| `privacy` | no | `public` / `private` / `secret`. Default from the config. `secret` is never displayed by the kit. |
| `title`, `body` | no | Text for data-only messages the kit displays (already localized by the server). |
| `image` | no | https URL, ≤ 1 MB. |
| `group` | no | Android group key / iOS thread id. |
| `collapse` | no | Replaces an earlier notification with the same key. |
| `expiresAt` | no | ISO-8601 UTC. An expired message is dropped. |
| `sender` | no | Chat: who wrote it, shown in a conversation notification. |
| `conversation` | no | Chat: messages with the same value share one notification (with `KitStyle.messaging`). |
| `conversationTitle` | no | Chat: name of a group conversation. |

A formal JSON Schema is in
[server/node/schema/payload.v1.schema.json](../server/node/schema/payload.v1.schema.json).

Don't use FCM-reserved keys (`from`, `notification`, `message_type`,
`google.*`, `gcm.*`). Keep the whole message under 4 KB.

## Sending from a backend

Register devices with your API (`DeviceRegistration.toJson()` is a ready
request body), then send with **firebase-admin ≥ 14.1** using the `fid`
target. `token` is deprecated.

```ts
import { getMessaging, type FidMessage } from 'firebase-admin/messaging';

function buildMessage(device: Device, n: RenderedNotification): FidMessage {
  return {
    fid: device.installationId,
    // Already localized for device.locale; generic text when device.discreet.
    notification: { title: n.title, body: n.body },
    data: {
      v: '1',
      id: n.id,
      type: n.type,
      route: n.route,
      params: JSON.stringify(n.params),
      privacy: 'private',
    },
    android: {
      priority: 'high', // only for messages that show something
      collapseKey: n.collapse,
      ttl: 24 * 60 * 60 * 1000,
      notification: { channelId: 'reminders', visibility: 'private', tag: n.collapse },
    },
    apns: {
      headers: { 'apns-priority': '10', ...(n.collapse && { 'apns-collapse-id': n.collapse }) },
      payload: { aps: { 'thread-id': n.group, ...(n.image && { 'mutable-content': 1 }) } },
      ...(n.image && { fcmOptions: { imageUrl: n.image } }),
    },
  };
}

// A send to a `fid` that FCM no longer knows fails with
// `installation-id-not-registered`, NOT `registration-token-not-registered`
// (that code is only for `token` sends). Checking only the token code
// deletes nothing, and dead rows pile up.
const DEAD = new Set([
  'messaging/installation-id-not-registered',
  'messaging/registration-token-not-registered', // old app versions, `token` rows
]);

// sendEach takes at most 500 messages per call.
for (let i = 0; i < messages.length; i += 500) {
  const chunk = messages.slice(i, i + 500);
  const result = await getMessaging().sendEach(chunk);
  result.responses.forEach((r, j) => {
    if (r.error && DEAD.has(r.error.code)) {
      // The device is gone; delete its row by the target it was sent to.
      // Don't delete on invalid-argument, rate limits or server errors.
      const m = chunk[j];
      void ('fid' in m ? devices.deleteByInstallationId(m.fid) : devices.deleteByToken(m.token));
    }
  });
}
```

The registration endpoint is an upsert keyed on `installationId`. When the
body has `replacesInstallationId` (FCM gave this phone a new ID) or
`replacesToken` (the app used to register FCM tokens), delete those rows
in the same transaction. Otherwise one phone keeps two rows and gets every
message twice.

```ts
// PUT /users/me/devices/:installationId, body = DeviceRegistration.toJson()
await db.transaction(async (tx) => {
  if (body.replacesInstallationId) await tx.devices.deleteByInstallationId(body.replacesInstallationId);
  if (body.replacesToken) await tx.devices.deleteByToken(body.replacesToken);
  await tx.devices.upsert({ ...body, userId, sessionId, lastSeenAt: new Date() });
});
```

**Moving an existing app from FCM tokens?** Read
[doc/migrating-from-tokens.md](migrating-from-tokens.md). It covers the
order (server first), keeping both kinds of row during the transition, and
`init(legacyToken:)`.

Server rules that keep notifications reliable:

- **Privacy.** For devices with `discreet = true`, write generic text into
  `notification`. On iOS, and on Android when the app is killed, the OS
  draws that text before any app code runs.
- **Language.** Store `locale` per device and render text in it. Don't use
  `loc-key`, because it follows the system language, not the app's.
- **High priority** only for messages that display something. Otherwise
  FCM may downgrade the app.
- **Staleness.** Delete rows not seen for about 60 days. The client
  re-sends its registration at least every 7 days.
- **Topics.** Send to `topic: 'lang_ar'` for broadcasts.

## Reminders

```dart
final reminders = Notiflow.instance.reminders;

await reminders.schedule(Reminder.daily(
  id: 'checkin', title: 'Daily check-in', body: 'How was your day?',
  hour: 21, minute: 0, route: '/checkin',
));
await reminders.schedule(Reminder.weekly(
  id: 'review', title: 'Weekly review', body: '...',
  weekday: DateTime.monday, hour: 9, minute: 0,
));
await reminders.schedule(Reminder.once(
  id: 'call', title: 'Call starts soon', body: '...',
  at: DateTime(2026, 12, 1, 18, 30),
));

await reminders.cancel('checkin');
final list = await reminders.scheduled();
```

- Times are local wall-clock times. Reminders are rescheduled when the
  device time zone changes (checked on resume) and when the language or
  discreet mode changes. The plugin's boot receiver keeps them across
  reboots.
- **Inexact by default.** The system may deliver a few minutes late.
  Exact delivery needs `init(preferExactReminders: true)` and the
  exact-alarm permission. Without it, the kit falls back to inexact and
  returns `ScheduleResult.inexact`.
- In discreet mode, reminders that aren't `PrivacyLevel.public` show the
  generic title and body.

## Conversations and replies

Chat messages can share one notification per conversation, listing the
latest lines with their senders, with a Reply button that works without
opening the app.

```dart
NotificationConfig(
  // ...
  stylesByType: const {'chat': KitStyle.messaging},
  actionsByType: const {
    'chat': [KitAction.reply(id: 'reply', title: 'Reply', placeholder: 'Message')],
  },
  selfName: 'You', // how the user appears in the conversation (localize it)
);
```

- The server sends **data-only** messages on Android, with `sender`,
  `conversation` and the text in `title` / `body`. A notification message
  would be drawn by the OS, one per push. `notiflow-server` does this for
  you. iOS gets an alert in the conversation's thread.
- The last 6 lines of each conversation are kept, in the background
  isolate too. Tapping the notification, or calling
  `Notiflow.instance.clearConversation(id)` when the chat screen opens,
  removes the notification and forgets them.
- In discreet mode, a private chat message falls back to the generic
  text: no names, no lines.

**Handling a reply without opening the app.** Pass a top-level function:

```dart
@pragma('vm:entry-point')
Future<void> onBackgroundAction(NotificationTap tap) async {
  if (tap.actionId == 'reply') {
    await myApi.sendMessage(tap.payload.conversation!, tap.input!);
  }
}

await Notiflow.instance.init(
  // ...
  backgroundHandler: onBackgroundAction,
);
```

It runs in a background isolate: no app state, no DI, no router. Create
what you need inside it (an HTTP client, a token from secure storage). If
it throws, or if you don't pass one, the action is kept and delivered on
`backgroundActions` the next time the app runs.

## Sounds and time-sensitive alerts

```dart
const KitChannel(
  id: 'orders',
  name: 'Orders',
  importance: KitImportance.high,
  sound: 'order_bell',       // android/app/src/main/res/raw/order_bell.mp3
  iosSound: 'order_bell.caf', // in the Runner bundle
  timeSensitive: true,        // iOS: breaks through Focus
);
```

- Android fixes a channel's sound when the channel is created, like its
  importance. To change it, use a new channel id.
- Time-sensitive needs the **Time Sensitive Notifications** capability in
  Xcode.
- Android: once two notifications of the same `group` are on screen,
  notiflow adds a summary notification that bundles them.

## Testing your app

`package:notiflow/testing.dart` runs a real `Notiflow` over in-memory
stand-ins for Firebase and the notification plugin. You can test your
router, registrar and screens without a device:

```dart
import 'package:notiflow/testing.dart';

test('a booking push opens the booking', () async {
  final router = MyRouter();
  final tester = await NotiflowTester.start(config: config, router: router);
  addTearDown(tester.dispose);

  await tester.tapPush({'id': 'm1', 'type': 'booking', 'route': '/b/42'});
  await tester.notiflow.setRoutingReady(ready: true);
  expect(router.lastPath, '/b/42');
});
```

| Call | Simulates |
| --- | --- |
| `NotiflowTester.start(launchedFrom: data)` | The app launched by tapping a push. |
| `receivePush(data, title:, body:)` | A push while the app is open. Check `shown` or `foregroundMessages`. |
| `tapPush(data)` | A tap on a pushed notification from the background. |
| `tapShown(actionId:, input:)` | A tap (or a button, or a reply) on a notification notiflow displayed. |
| `completeRegistration(fid)` | FCM handing out an Installation ID. |
| `runBackgroundHandler(handler, data:, actionId:, input:)` | Your background handler, as the isolate calls it. |

The repository's own device tests use the same tester with
`useDeviceNotifications: true` and [patrol](https://pub.dev/packages/patrol).
See `example/patrol_test/`.

## Doctor

From your app's folder:

```sh
dart run notiflow:doctor
```

It checks the Android manifest (and the merged one after a build), Gradle,
the status-bar icon and `keep.xml`, `Info.plist`, `AppDelegate.swift`, the
push entitlement and the Firebase files. Each problem comes with the fix
and a link to this guide. It exits with 1 on a failure, so you can run it
in CI.

## Server package

[`notiflow-server`](../server/node/) is the backend half for Node:
`buildMessage`, `sendToDevices` (batches, dead-device cleanup) and
`planRegistration` (no duplicate rows). See its README.

## Troubleshooting

**A notification doesn't show.** Go through this list in order:

1. **Permission.** Check `Notiflow.instance.permission`. On Android
   13+ it must be `granted`. Also check the app's notification settings
   and the channel (the user can turn off a single channel).
2. **Registered?** `installationId` is non-null only after permission and
   `register()`. On iOS this also needs an APNs token, which never arrives
   on a simulator without the push capability. Look for the observer log
   "no APNs token yet".
3. **The right target.** The server must send to the **FID** (`fid:`), not
   a token, from firebase-admin ≥ 14.1. A registration that was deleted
   (`installation-id-not-registered`) won't come back until the app
   registers again.
4. **Merged manifest** still has `firebase_messaging_installation_id_enabled=true`.
5. **Foreground policy.** In the foreground, `inApp` and `silent` types
   never show a system notification. They arrive on `foregroundMessages`.
6. **De-dup and expiry.** The same `id` is shown once. A message past
   `expiresAt` is dropped. Watch for `dropped` events in your observer.
7. **Privacy.** `privacy: secret` is never displayed by the kit.
8. **Channel.** An unknown `channel` falls back to `defaultChannelId`. On
   Android 8+, a channel's importance can't be raised after it's created;
   reinstall the app to reset it.
9. **Icon.** A missing or coloured `ic_stat_notify` shows a blank square
   or fails silently in release builds. Check `keep.xml`.
10. **Android, app killed.** A data-only message needs `priority: high` to
    wake the app. Notification messages are drawn by the OS.
11. **Force-stopped app or battery saver.** See the limits below.
12. **iOS.** Check the Push capability, the APNs key uploaded to Firebase,
    `configureNotificationCenterDelegate()` in `didFinishLaunching`, and
    that you're testing on a real device.

**A tap doesn't open anything.** Did you call `setRoutingReady(true)`? Is
your router throwing (the observer logs `route ... failed`)? A push tap is
routed only once per message id, by design.

**Registration never reaches the backend.** Check `attachUser` was called.
Your registrar must return `RegistrarRetryLater` for network errors, not
throw (a throw is treated as retry later). The retries run in the
background: `attachUser`, `detachUser` and `init` return after the first
attempt. After 8 tries the kit waits for the next app start, resume or
`retryPendingSync()`.

## Known platform limits

- **Force-stopped Android apps** (Settings → Force stop) receive nothing
  until the user opens the app again. This is Android behaviour.
- **iOS, app swiped away:** notification messages still show, but no Dart
  code runs for them until the app is opened.
- **OEM battery savers** (Xiaomi/HyperOS, Oppo/Realme, Transsion, some
  Samsung modes) can delay or drop background work and data-only
  messages. Prefer notification messages for anything time-sensitive, and
  tell users how to exempt the app.
- **No custom lock-screen text on Android from Flutter.**
  `flutter_local_notifications` can't set a public version of a
  notification. In discreet mode, the kit shows the generic title and body
  for private messages itself, and sets `visibility: private`. Text the OS
  draws for notification messages comes from the server, so the server
  must send generic text to discreet devices.
- **Dismissals** aren't reported by either plugin, so there's no
  "dismissed" event.
- **Exact alarms** aren't granted by default on Android 14+. Reminders are
  inexact unless you opt in.
- **iOS images** need the Notification Service Extension. Images are
  capped at 1 MB.
- **iOS button titles** are registered at launch, so a language change
  takes effect on the next launch.

## Example app

[`example/`](../example/) has one screen with a section for each scenario:
permission flow, foreground show / inApp / silent, taps from the background
and from a killed app, buttons, reminders, topics, discreet mode and the
routing gate. To run it:

```sh
cd example
flutterfire configure --platforms=android,ios   # writes the Firebase files (not committed)
flutter run
```

Then send a push to the Installation ID shown on screen. The JSON in
[Sending from a backend](#sending-from-a-backend) works, with `type` set to
`demo.show`, `demo.inapp`, `demo.silent`, `demo.actions` or `demo.chat`
(data-only, with `sender`, `conversation: demo` and `privacy: public`).

## Development

`tool/check.sh` (macOS/Linux) or `tool\check.bat` (Windows) runs what CI
runs: format, analyze, test.

## License

MIT, see [LICENSE](../LICENSE).
