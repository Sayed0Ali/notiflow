import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/src/doctor/checks.dart';

const _goodManifest = '''
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
  <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
  <application>
    <meta-data android:value="true"
        android:name="firebase_messaging_installation_id_enabled" />
    <meta-data android:name="firebase_messaging_auto_init_enabled" android:value="false" />
    <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="general" />
    <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat_notify" />
    <receiver android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
    <receiver android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver" />
    <receiver android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" />
  </application>
</manifest>
''';

const _goodGradle = '''
android {
    compileSdk = 37
    compileOptions { isCoreLibraryDesugaringEnabled = true }
    defaultConfig { minSdk = maxOf(24, flutter.minSdkVersion) }
}
dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }
''';

const _goodPlist = '''
<dict>
  <key>FirebaseMessagingInstallationIdEnabled</key>
  <true/>
  <key>FirebaseMessagingAutoInitEnabled</key>
  <false/>
  <key>UIBackgroundModes</key>
  <array><string>remote-notification</string></array>
</dict>
''';

ProjectFiles _good({
  String manifest = _goodManifest,
  String gradle = _goodGradle,
  String plist = _goodPlist,
  String delegate =
      'configureNotificationCenterDelegate() setPluginRegistrantCallback',
  String? entitlements = '<key>aps-environment</key>',
}) => ProjectFiles(
  hasAndroid: true,
  manifest: manifest,
  appGradle: gradle,
  androidDrawables: const {'ic_stat_notify', 'launch_background'},
  keepXml: 'tools:keep="@drawable/ic_stat_notify"',
  hasGoogleServicesJson: true,
  hasIos: true,
  infoPlist: plist,
  appDelegate: delegate,
  entitlements: entitlements,
  hasGoogleServiceInfoPlist: true,
);

List<String> _failing(ProjectFiles files) => [
  for (final check in runChecks(files))
    if (check.status != CheckStatus.ok) check.title,
];

void main() {
  test('a correct project passes every check', () {
    expect(_failing(_good()), isEmpty);
  });

  test('meta-data is read whatever the attribute order', () {
    final meta = metaData(_goodManifest);
    expect(meta['firebase_messaging_installation_id_enabled'], 'true');
    expect(
      meta['com.google.firebase.messaging.default_notification_icon'],
      '@drawable/ic_stat_notify',
    );
  });

  test('token mode, low SDKs and missing pieces are reported', () {
    final failing = _failing(
      _good(
        manifest: _goodManifest
            .replaceFirst('android:value="true"', 'android:value="false"')
            .replaceFirst('POST_NOTIFICATIONS', 'INTERNET'),
        gradle: _goodGradle
            .replaceFirst('compileSdk = 37', 'compileSdk = 35')
            .replaceFirst('maxOf(24, flutter.minSdkVersion)', '21'),
        plist: _goodPlist.replaceFirst('<true/>', '<false/>'),
        delegate: '',
        entitlements: null,
      ),
    );
    expect(failing, [
      'Android: registration by Installation ID is on',
      'Android: POST_NOTIFICATIONS permission (Android 13+)',
      'Android: compileSdk is 37 or newer',
      'Android: minSdk is 24 or newer',
      'iOS: registration by Installation ID is on',
      'iOS: AppDelegate sets the notification delegate at launch',
      'iOS: buttons can run Dart in the background',
      'iOS: the Push Notifications capability is on',
    ]);
  });

  test('warnings do not count as failures', () {
    final checks = runChecks(
      _good(manifest: _goodManifest.replaceFirst('RECEIVE_BOOT', 'X')),
    );
    final notOk = checks.where((c) => c.status != CheckStatus.ok).single;
    expect(notOk.status, CheckStatus.warning);
    expect(notOk.fix, contains('RECEIVE_BOOT_COMPLETED'));
  });

  test('plistBool reads true, false and missing keys', () {
    expect(plistBool(_goodPlist, 'FirebaseMessagingAutoInitEnabled'), false);
    expect(plistBool(_goodPlist, 'Missing'), isNull);
  });
}
