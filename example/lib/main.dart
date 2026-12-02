import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow_example/src/demo_page.dart';
import 'package:notiflow_example/src/demo_services.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 1. Firebase first. It reads google-services.json /
  //    GoogleService-Info.plist (see the README: `flutterfire configure`).
  String? setupError;
  try {
    await Firebase.initializeApp();
    // 2. Then the kit, before runApp, so a cold-start tap is caught.
    await Notiflow.instance.init(
      config: buildConfig(),
      router: DemoRouter(navigatorKey),
      registrar: LoggingRegistrar(),
      observer: LoggingObserver(),
      appVersion: '0.2.0',
      backgroundHandler: demoBackgroundHandler,
    );
    // A signed-in user; the registrar logs what a backend would get.
    unawaited(Notiflow.instance.attachUser('demo-user'));
  } on Object catch (error) {
    setupError = '$error';
  }
  runApp(ExampleApp(setupError: setupError));
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({this.setupError, super.key});

  final String? setupError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'notiflow example',
      navigatorKey: navigatorKey,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: setupError == null
          ? const DemoPage()
          : _SetupErrorPage(error: setupError!),
    );
  }
}

class _SetupErrorPage extends StatelessWidget {
  const _SetupErrorPage({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Firebase is not configured')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Run `flutterfire configure` in example/ (or add '
          'android/app/google-services.json and '
          'ios/Runner/GoogleService-Info.plist), then restart.\n\n$error',
        ),
      ),
    );
  }
}
