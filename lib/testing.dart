/// Test your app's notification code without Firebase or a device.
///
/// ```dart
/// import 'package:notiflow/testing.dart';
/// ```
///
/// `NotiflowTester` runs a real `Notiflow` over in-memory stand-ins, and
/// lets you simulate pushes, taps, replies and registration.
library;

export 'src/testing/notiflow_tester.dart'
    show NotiflowTester, ShownNotification;
