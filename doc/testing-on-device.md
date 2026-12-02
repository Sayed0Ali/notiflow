# Testing on a device

Unit tests and `NotiflowTester` cover notiflow's logic. CI also runs
`example/patrol_test/` on an Android emulator. Those tests tap real
notifications in the shade, so they prove routing and conversations
against the real plugin.

Some things only a person with a phone can check: a killed app, a real
push from FCM, iOS, OEM battery savers. Run this list before a release,
on one Android phone and one iPhone, and record the screen.

## Setup

1. `cd example && flutterfire configure --platforms=android,ios`
2. `dart run notiflow:doctor`: every check should pass. For iOS, first
   add the Push Notifications capability to Runner in Xcode (Signing &
   Capabilities). The example doesn't ship one, because the entitlement
   is tied to your Apple team.
3. `flutter run --release`, allow notifications, and copy the
   Installation ID from the screen.
4. Send pushes to it with `notiflow-server`, or with the JSON in the
   guide's [Sending from a backend](guide.md#sending-from-a-backend).

## Scenarios

| # | Do | Expect |
| --- | --- | --- |
| 1 | App in the foreground, send `type: demo.show`. | A system notification. |
| 2 | Same, with `demo.inapp`, then `demo.silent`. | A snack bar, then only a log line. No system notification. |
| 3 | **Cold start:** swipe the app away, send `demo.show` with `route`, then tap it. | The app opens, the splash runs for 2 s, then the route opens **once**. |
| 4 | Repeat 3, but turn "Routing ready" off before swiping the app away. | The tap waits until you turn it on. |
| 5 | App in the background, send two data-only `demo.chat` messages with the same `conversation`. | **One** notification showing both lines and the sender. |
| 6 | Use Reply on it, without opening the app. | The demo's background handler logs the text (`adb logcat \| grep notiflow`). |
| 7 | Open the app and tap "Mark read". | The chat notification disappears. |
| 8 | Turn on discreet mode and send a `privacy: private` message. | The generic title and body, also on the lock screen. |
| 9 | Schedule "one minute later", then reboot the phone. | The reminder still arrives. |
| 10 | Send `demo.actions`, then tap "Mark done" without opening the app. | It's handled in the background. No app screen opens. |

For each scenario, note the device, the OS version and the result.
Recordings of 3, 5 and 6 make the best demo for the README.
