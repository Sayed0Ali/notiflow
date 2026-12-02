# notiflow example

One screen, one section per scenario: permission flow, foreground
show / inApp / silent, taps from background and killed states, buttons,
reminders, topics, discreet mode and the routing gate.

```sh
flutterfire configure --platforms=android,ios   # Firebase files, not committed
flutter run
```

Without the Firebase files the app builds and shows a setup screen.
Native setup (manifest, Gradle, AppDelegate, Info.plist) follows the
[full guide](../doc/guide.md).
