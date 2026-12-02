// Checks a Flutter app's Android and iOS setup for notiflow.
//
//   dart run notiflow:doctor [path-to-app]
//
// Exits with 1 when a check fails, so it can run in CI.

import 'dart:io';

import 'package:notiflow/src/doctor/checks.dart';

const _guide = 'https://github.com/Sayed0Ali/notiflow/blob/main/doc/guide.md';

void main(List<String> args) {
  final root = Directory(args.isEmpty ? '.' : args.first);
  if (!File('${root.path}/pubspec.yaml').existsSync()) {
    stderr.writeln('notiflow doctor: no pubspec.yaml in ${root.absolute.path}');
    exitCode = 2;
    return;
  }
  final checks = runChecks(readProject(root.path));
  if (checks.isEmpty) {
    stdout.writeln('notiflow doctor: no android/ or ios/ folder found.');
    return;
  }
  for (final check in checks) {
    final label = switch (check.status) {
      CheckStatus.ok => '[ok]  ',
      CheckStatus.warning => '[warn]',
      CheckStatus.error => '[FAIL]',
    };
    stdout.writeln('$label ${check.title}');
    if (check.fix != null) stdout.writeln('       ${check.fix}');
    if (check.docs != null) stdout.writeln('       $_guide#${check.docs}');
  }
  final failed = checks.where((c) => c.status == CheckStatus.error).length;
  final warned = checks.where((c) => c.status == CheckStatus.warning).length;
  stdout
    ..writeln()
    ..writeln(
      failed == 0 && warned == 0
          ? 'All ${checks.length} checks passed.'
          : '$failed failed, $warned warnings, ${checks.length} checks.',
    );
  if (failed > 0) exitCode = 1;
}

/// Reads the files the checks need from the app at [root].
ProjectFiles readProject(String root) {
  String? read(String path) {
    final file = File('$root/$path');
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  final res = Directory('$root/android/app/src/main/res');
  final drawables = <String>{
    if (res.existsSync())
      for (final dir in res.listSync().whereType<Directory>())
        if (dir.uri.pathSegments.reversed.skip(1).first.startsWith('drawable'))
          for (final file in dir.listSync().whereType<File>())
            file.uri.pathSegments.last.split('.').first,
  };
  final merged = Directory('$root/build/app/intermediates/merged_manifests');
  String? mergedManifest;
  if (merged.existsSync()) {
    for (final file in merged.listSync(recursive: true).whereType<File>()) {
      if (file.path.endsWith('AndroidManifest.xml')) {
        mergedManifest = file.readAsStringSync();
        break;
      }
    }
  }
  final runner = Directory('$root/ios/Runner');
  final entitlements = runner.existsSync()
      ? [
          for (final file in runner.listSync().whereType<File>())
            if (file.path.endsWith('.entitlements')) file.readAsStringSync(),
        ].join('\n')
      : null;
  return ProjectFiles(
    hasAndroid: Directory('$root/android').existsSync(),
    manifest: read('android/app/src/main/AndroidManifest.xml'),
    mergedManifest: mergedManifest,
    appGradle:
        read('android/app/build.gradle.kts') ??
        read('android/app/build.gradle'),
    androidDrawables: drawables,
    keepXml: read('android/app/src/main/res/raw/keep.xml'),
    hasGoogleServicesJson: File(
      '$root/android/app/google-services.json',
    ).existsSync(),
    hasIos: Directory('$root/ios').existsSync(),
    infoPlist: read('ios/Runner/Info.plist'),
    appDelegate: read('ios/Runner/AppDelegate.swift'),
    entitlements: entitlements,
    hasGoogleServiceInfoPlist: File(
      '$root/ios/Runner/GoogleService-Info.plist',
    ).existsSync(),
  );
}
