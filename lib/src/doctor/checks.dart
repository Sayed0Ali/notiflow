/// The checks behind `dart run notiflow:doctor`. Pure functions over file
/// contents, so they need no Flutter and are easy to test.
library;

import 'package:meta/meta.dart';

/// How a check turned out.
enum CheckStatus {
  /// Set up correctly.
  ok,

  /// Works, but something will go wrong in some cases.
  warning,

  /// Notifications won't work until it's fixed.
  error,
}

/// One finding.
@immutable
class DoctorCheck {
  /// Creates a finding.
  const DoctorCheck(this.status, this.title, {this.fix, this.docs});

  /// The outcome.
  final CheckStatus status;

  /// What was checked.
  final String title;

  /// What to change, when not ok.
  final String? fix;

  /// Section of the guide that explains it.
  final String? docs;
}

/// The project files the doctor reads. Null means the file isn't there.
@immutable
class ProjectFiles {
  /// Collects the files.
  const ProjectFiles({
    this.hasAndroid = false,
    this.manifest,
    this.mergedManifest,
    this.appGradle,
    this.androidDrawables = const {},
    this.keepXml,
    this.hasGoogleServicesJson = false,
    this.hasIos = false,
    this.infoPlist,
    this.appDelegate,
    this.entitlements,
    this.hasGoogleServiceInfoPlist = false,
  });

  /// Whether `android/` exists.
  final bool hasAndroid;

  /// `android/app/src/main/AndroidManifest.xml`.
  final String? manifest;

  /// The merged manifest of the last build, if there is one.
  final String? mergedManifest;

  /// `android/app/build.gradle.kts` (or `build.gradle`).
  final String? appGradle;

  /// Names (without extension) in `res/drawable*`.
  final Set<String> androidDrawables;

  /// `res/raw/keep.xml`.
  final String? keepXml;

  /// Whether `android/app/google-services.json` exists.
  final bool hasGoogleServicesJson;

  /// Whether `ios/` exists.
  final bool hasIos;

  /// `ios/Runner/Info.plist`.
  final String? infoPlist;

  /// `ios/Runner/AppDelegate.swift`.
  final String? appDelegate;

  /// `ios/Runner/*.entitlements`, joined.
  final String? entitlements;

  /// Whether `ios/Runner/GoogleService-Info.plist` exists.
  final bool hasGoogleServiceInfoPlist;
}

const _android = 'android-setup';
const _ios = 'ios-setup';
const _firebase = 'firebase-project';
const _fidKey = 'firebase_messaging_installation_id_enabled';
const _delegateCall =
    'FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()';

/// Runs every check that applies to [files].
List<DoctorCheck> runChecks(ProjectFiles files) => [
  if (files.hasAndroid) ...androidChecks(files),
  if (files.hasIos) ...iosChecks(files),
];

/// The Android checks.
List<DoctorCheck> androidChecks(ProjectFiles files) {
  final checks = <DoctorCheck>[
    _check(
      files.hasGoogleServicesJson,
      'Android: google-services.json is in android/app',
      fix: 'Run `flutterfire configure --platforms=android,ios`.',
      docs: _firebase,
    ),
  ];
  final manifest = files.manifest;
  if (manifest == null) {
    return [
      ...checks,
      const DoctorCheck(
        CheckStatus.error,
        'Android: AndroidManifest.xml not found',
        fix: 'Expected android/app/src/main/AndroidManifest.xml.',
      ),
    ];
  }
  final meta = metaData(manifest);
  final icon = meta['com.google.firebase.messaging.default_notification_icon'];
  final iconName = icon?.split('/').last;
  checks.addAll([
    _check(
      meta[_fidKey] == 'true',
      'Android: registration by Installation ID is on',
      fix:
          'Add the $_fidKey meta-data with android:value="true" to '
          '<application>.',
      docs: _android,
    ),
    _check(
      meta['firebase_messaging_auto_init_enabled'] == 'false',
      'Android: FCM waits for permission (auto-init off)',
      fix:
          'Add the firebase_messaging_auto_init_enabled meta-data with '
          'android:value="false".',
      docs: _android,
      severity: CheckStatus.warning,
    ),
    _check(
      manifest.contains('android.permission.POST_NOTIFICATIONS'),
      'Android: POST_NOTIFICATIONS permission (Android 13+)',
      fix: 'Add the android.permission.POST_NOTIFICATIONS permission.',
      docs: _android,
    ),
    _check(
      meta.containsKey(
        'com.google.firebase.messaging.default_notification_channel_id',
      ),
      'Android: a default channel for notification messages',
      fix:
          'Add the default_notification_channel_id meta-data; it must be '
          'one of NotificationConfig.channels.',
      docs: _android,
      severity: CheckStatus.warning,
    ),
    _check(
      iconName != null && files.androidDrawables.contains(iconName),
      iconName == null
          ? 'Android: a status-bar icon for notification messages'
          : 'Android: status-bar icon @drawable/$iconName exists',
      fix:
          'Add res/drawable/ic_stat_notify (white on transparent) and the '
          'default_notification_icon meta-data.',
      docs: _android,
    ),
    _check(
      iconName != null && (files.keepXml?.contains(iconName) ?? false),
      'Android: release builds keep the icon (res/raw/keep.xml)',
      fix:
          'Add res/raw/keep.xml with '
          'tools:keep="@drawable/${iconName ?? 'ic_stat_notify'}".',
      docs: _android,
      severity: CheckStatus.warning,
    ),
    _check(
      [
        'ScheduledNotificationReceiver',
        'ScheduledNotificationBootReceiver',
        'ActionBroadcastReceiver',
      ].every(manifest.contains),
      'Android: flutter_local_notifications receivers (reminders, buttons)',
      fix: 'Copy the three <receiver> entries from the guide.',
      docs: _android,
    ),
    _check(
      manifest.contains('android.permission.RECEIVE_BOOT_COMPLETED'),
      'Android: reminders survive a reboot (RECEIVE_BOOT_COMPLETED)',
      fix: 'Add the android.permission.RECEIVE_BOOT_COMPLETED permission.',
      docs: _android,
      severity: CheckStatus.warning,
    ),
  ]);

  final merged = files.mergedManifest;
  if (merged != null) {
    checks.add(
      _check(
        metaData(merged)[_fidKey] == 'true',
        'Android: the merged manifest still has Installation ID mode on',
        fix:
            'A library overrides firebase_messaging_installation_id_enabled; '
            'add tools:replace="android:value" to your meta-data.',
        docs: _android,
      ),
    );
  }

  final gradle = files.appGradle;
  if (gradle != null) {
    final compileSdk = _int(
      RegExp(r'compileSdk(?:Version)?\s*=?\s*(\d+)'),
      gradle,
    );
    checks.addAll([
      _check(
        compileSdk != null && compileSdk >= 37,
        'Android: compileSdk is 37 or newer',
        fix: 'Set compileSdk = 37 (flutter_local_notifications 23).',
        docs: _android,
      ),
      _check(
        RegExp(r'minSdk[^\n]*\b(2[4-9]|[3-9]\d)\b').hasMatch(gradle),
        'Android: minSdk is 24 or newer',
        fix: 'Set minSdk = maxOf(24, flutter.minSdkVersion).',
        docs: _android,
      ),
      _check(
        RegExp(
              r'(is)?[cC]oreLibraryDesugaringEnabled\s*=?\s*true',
            ).hasMatch(gradle) &&
            gradle.contains('desugar_jdk_libs'),
        'Android: core library desugaring is on',
        fix:
            'Set isCoreLibraryDesugaringEnabled = true and add the '
            'com.android.tools:desugar_jdk_libs:2.1.4 dependency.',
        docs: _android,
      ),
    ]);
  }
  return checks;
}

/// The iOS checks.
List<DoctorCheck> iosChecks(ProjectFiles files) {
  final checks = <DoctorCheck>[
    _check(
      files.hasGoogleServiceInfoPlist,
      'iOS: GoogleService-Info.plist is in ios/Runner',
      fix: 'Run `flutterfire configure --platforms=android,ios`.',
      docs: _firebase,
    ),
  ];
  final plist = files.infoPlist;
  if (plist != null) {
    checks.addAll([
      _check(
        plistBool(plist, 'FirebaseMessagingInstallationIdEnabled') ?? false,
        'iOS: registration by Installation ID is on',
        fix:
            'Set FirebaseMessagingInstallationIdEnabled to true in Info.plist.',
        docs: _ios,
      ),
      _check(
        plistBool(plist, 'FirebaseMessagingAutoInitEnabled') == false,
        'iOS: FCM waits for permission (auto-init off)',
        fix: 'Set FirebaseMessagingAutoInitEnabled to false in Info.plist.',
        docs: _ios,
        severity: CheckStatus.warning,
      ),
      _check(
        plist.contains('<string>remote-notification</string>'),
        'iOS: Background Modes include Remote notifications',
        fix:
            'Signing & Capabilities: add Background Modes > Remote '
            'notifications.',
        docs: _ios,
      ),
      _check(
        plistBool(plist, 'FirebaseAppDelegateProxyEnabled') != false,
        'iOS: method swizzling is on',
        fix: 'Remove FirebaseAppDelegateProxyEnabled = NO from Info.plist.',
        docs: _ios,
      ),
    ]);
  }
  final delegate = files.appDelegate;
  if (delegate != null) {
    checks.addAll([
      _check(
        delegate.contains('configureNotificationCenterDelegate'),
        'iOS: AppDelegate sets the notification delegate at launch',
        fix: 'Call $_delegateCall in didFinishLaunchingWithOptions.',
        docs: _ios,
      ),
      _check(
        delegate.contains('setPluginRegistrantCallback'),
        'iOS: buttons can run Dart in the background',
        fix:
            'Call FlutterLocalNotificationsPlugin.setPluginRegistrantCallback '
            'in AppDelegate.',
        docs: _ios,
        severity: CheckStatus.warning,
      ),
    ]);
  }
  checks.add(
    _check(
      files.entitlements?.contains('aps-environment') ?? false,
      'iOS: the Push Notifications capability is on',
      fix: 'Signing & Capabilities: add Push Notifications.',
      docs: _ios,
    ),
  );
  return checks;
}

/// `android:name` to `android:value` (or `android:resource`) of every
/// `<meta-data>` in [manifest].
Map<String, String> metaData(String manifest) {
  final result = <String, String>{};
  for (final tag in RegExp(r'<meta-data\b[^>]*>').allMatches(manifest)) {
    final text = tag.group(0)!;
    final name = _attribute(text, 'name');
    final value = _attribute(text, 'value') ?? _attribute(text, 'resource');
    if (name != null && value != null) result[name] = value;
  }
  return result;
}

/// The boolean after `<key>[key]</key>` in a plist, or null.
bool? plistBool(String plist, String key) {
  final match = RegExp(
    '<key>${RegExp.escape(key)}</key>\\s*<(true|false)\\s*/>',
  ).firstMatch(plist);
  return match == null ? null : match.group(1) == 'true';
}

String? _attribute(String tag, String name) =>
    RegExp('android:$name\\s*=\\s*"([^"]*)"').firstMatch(tag)?.group(1);

int? _int(RegExp pattern, String text) =>
    int.tryParse(pattern.firstMatch(text)?.group(1) ?? '');

DoctorCheck _check(
  bool passed,
  String title, {
  required String fix,
  String? docs,
  CheckStatus severity = CheckStatus.error,
}) => passed
    ? DoctorCheck(CheckStatus.ok, title)
    : DoctorCheck(severity, title, fix: fix, docs: docs);
