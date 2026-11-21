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

  /// JSON, also the shape a backend can accept as is.
  Map<String, Object?> toJson() => {
    'installationId': installationId,
    'platform': platform.name,
    'locale': locale,
    'timezone': timezone,
    'discreet': discreet,
    'pushEnabled': pushEnabled,
    'appVersion': appVersion,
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
      other.appVersion == appVersion;

  @override
  int get hashCode => Object.hash(
    installationId,
    platform,
    locale,
    timezone,
    discreet,
    pushEnabled,
    appVersion,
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
  /// Creates or updates the device (an idempotent upsert).
  Future<RegistrarResult> register(DeviceRegistration registration);

  /// Removes the device. Not finding it counts as success.
  Future<RegistrarResult> unregister(String installationId);
}
