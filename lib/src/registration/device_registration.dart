import 'package:meta/meta.dart';

/// The platform a device runs.
enum DevicePlatform {
  /// Android.
  android,

  /// iOS.
  ios,
}

/// What the backend stores about this installation.
@immutable
class DeviceRegistration {
  /// Creates a registration.
  const DeviceRegistration({
    required this.installationId,
    required this.platform,
    required this.locale,
    required this.timezone,
    required this.discreet,
    required this.pushEnabled,
    this.appVersion,
    this.replacesInstallationId,
    this.replacesToken,
  });

  /// Reads a registration written by `toJson`.
  factory DeviceRegistration.fromJson(Map<String, Object?> json) =>
      DeviceRegistration(
        installationId: json['installationId']! as String,
        platform: DevicePlatform.values.byName(json['platform']! as String),
        locale: json['locale']! as String,
        timezone: json['timezone']! as String,
        discreet: json['discreet']! as bool,
        pushEnabled: json['pushEnabled']! as bool,
        appVersion: json['appVersion'] as String?,
        replacesInstallationId: json['replacesInstallationId'] as String?,
        replacesToken: json['replacesToken'] as String?,
      );

  /// Firebase Installation ID: the send target (`fid`).
  final String installationId;

  /// Android or iOS.
  final DevicePlatform platform;

  /// Language the server writes notifications in (`ar`, `en`).
  final String locale;

  /// IANA zone name, e.g. `Africa/Cairo`.
  final String timezone;

  /// Private messages must get generic text.
  final bool discreet;

  /// The OS permission allows notifications.
  final bool pushEnabled;

  /// App version, for support.
  final String? appVersion;

  /// The Installation ID this device had before FCM gave it the current
  /// one. The backend deletes that row in the same upsert, so the phone
  /// keeps one row and gets each message once. Sent until the backend
  /// accepts the new id.
  final String? replacesInstallationId;

  /// The FCM registration token this device used before the app moved to
  /// Installation IDs (`Notiflow.init(legacyToken:)`). The backend
  /// deletes the token row in the same upsert. Sent until the backend
  /// accepts it once.
  final String? replacesToken;

  /// What the backend keeps for the device: this registration without
  /// the one-off `replaces...` fields.
  DeviceRegistration get withoutReplacements =>
      replacing(installationId: null, token: null);

  /// This registration, also replacing an old Installation ID and/or an
  /// old FCM token.
  DeviceRegistration replacing({
    required String? installationId,
    required String? token,
  }) => DeviceRegistration(
    installationId: this.installationId,
    platform: platform,
    locale: locale,
    timezone: timezone,
    discreet: discreet,
    pushEnabled: pushEnabled,
    appVersion: appVersion,
    replacesInstallationId: installationId,
    replacesToken: token,
  );

  /// JSON, also the shape a backend can accept as is. The `replaces...`
  /// keys appear only when set.
  Map<String, Object?> toJson() => {
    'installationId': installationId,
    'platform': platform.name,
    'locale': locale,
    'timezone': timezone,
    'discreet': discreet,
    'pushEnabled': pushEnabled,
    'appVersion': appVersion,
    if (replacesInstallationId != null)
      'replacesInstallationId': replacesInstallationId,
    if (replacesToken != null) 'replacesToken': replacesToken,
  };

  @override
  bool operator ==(Object other) =>
      other is DeviceRegistration &&
      other.installationId == installationId &&
      other.platform == platform &&
      other.locale == locale &&
      other.timezone == timezone &&
      other.discreet == discreet &&
      other.pushEnabled == pushEnabled &&
      other.appVersion == appVersion &&
      other.replacesInstallationId == replacesInstallationId &&
      other.replacesToken == replacesToken;

  @override
  int get hashCode => Object.hash(
    installationId,
    platform,
    locale,
    timezone,
    discreet,
    pushEnabled,
    appVersion,
    replacesInstallationId,
    replacesToken,
  );
}

/// What the backend said.
sealed class RegistrarResult {
  const RegistrarResult();
}

/// Saved.
final class RegistrarOk extends RegistrarResult {
  /// Creates the result.
  const RegistrarOk();
}

/// Not saved, try again later (offline, timeout, 5xx, 429).
final class RegistrarRetryLater extends RegistrarResult {
  /// Creates the result; [after] overrides the backoff (`Retry-After`).
  const RegistrarRetryLater({this.after});

  /// How long to wait, when the server said.
  final Duration? after;
}

/// Not saved and retrying won't help (signed out, invalid data).
final class RegistrarRejected extends RegistrarResult {
  /// Creates the result.
  const RegistrarRejected(this.reason);

  /// Why, for the log.
  final String reason;
}

/// Sends this installation to the app's backend. The app implements it.
abstract interface class DeviceRegistrar {
  /// Creates or updates the device (an idempotent upsert keyed on
  /// `installationId`). When `replacesInstallationId` or `replacesToken`
  /// is set, delete those rows in the same transaction.
  Future<RegistrarResult> register(DeviceRegistration registration);

  /// Removes the device. Not finding it counts as success.
  Future<RegistrarResult> unregister(String installationId);
}
