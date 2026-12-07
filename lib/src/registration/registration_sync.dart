import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:notiflow/src/observability/notification_observer.dart';
import 'package:notiflow/src/platform/key_value_store.dart';
import 'package:notiflow/src/registration/device_registration.dart';
import 'package:notiflow/src/registration/retry_policy.dart';

/// Keeps the backend's copy of this installation in step with the app.
///
/// What should be registered is derived from the current state (user,
/// installation id, device settings), so it is never lost; only a
/// pending unregister is persisted. Triggers that arrive while a sync
/// runs are coalesced into one more run.
///
/// A sync never holds its caller through a backoff: the returned future
/// completes after the first attempt (or the first wait for a retry), and
/// the retries go on in the background. [whenIdle] waits for all of it.
class RegistrationSync {
  /// Creates the sync.
  RegistrationSync({
    required this._store,
    required this.platform,
    required this._observer,
    this._registrar,
    this.retry = const RetryPolicy(),
    this.refreshAfter = const Duration(days: 7),
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _sleep = sleep ?? Future<void>.delayed,
       _random = random ?? Random();

  /// Where the last successful registration is kept.
  static const String syncedKey = 'notiflow.registration';

  /// Where an unregister that hasn't reached the backend is kept.
  static const String pendingUnregisterKey = 'notiflow.pending_unregister';

  /// The legacy FCM token the backend already accepted as replaced.
  static const String legacyTokenSentKey = 'notiflow.legacy_token_sent';

  /// The device's platform.
  final DevicePlatform platform;

  /// Backoff for failed calls.
  final RetryPolicy retry;

  /// An unchanged registration is sent again after this long, so the
  /// backend's `lastSeenAt` stays fresh.
  final Duration refreshAfter;

  final KeyValueStore _store;
  final NotificationObserver _observer;
  final DeviceRegistrar? _registrar;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;
  final Random _random;

  String? _installationId;
  String? _userId;
  String _locale = 'en';
  String _timezone = 'UTC';
  String? _appVersion;
  bool _discreet = true;
  bool _pushEnabled = false;
  String? _legacyToken;

  Future<void>? _running;
  Completer<void>? _settled;
  bool _again = false;

  /// The signed-in user, if any.
  String? get userId => _userId;

  /// The current installation id, if FCM delivered one.
  String? get installationId => _installationId;

  /// What should be on the backend now, or null.
  DeviceRegistration? get desired {
    final id = _installationId;
    if (id == null || _userId == null) return null;
    return DeviceRegistration(
      installationId: id,
      platform: platform,
      locale: _locale,
      timezone: _timezone,
      discreet: _discreet,
      pushEnabled: _pushEnabled,
      appVersion: _appVersion,
    );
  }

  /// The FCM token an earlier, token-based release of the app stored.
  /// It is sent as `replacesToken` with the next registration, until the
  /// backend accepts it once. Takes effect on the next sync.
  void setLegacyToken(String? token) {
    _legacyToken = (token == null || token.isEmpty) ? null : token;
  }

  /// FCM delivered (possibly a new) installation id.
  Future<void> setInstallationId(String id) {
    _installationId = id;
    return sync();
  }

  /// A user signed in (or the session was restored).
  Future<void> attachUser(String userId) {
    _userId = userId;
    return sync();
  }

  /// The user signed out (or became a guest).
  Future<void> detachUser() async {
    _userId = null;
    final synced = await _readSynced();
    if (synced != null) {
      await _store.setString(
        pendingUnregisterKey,
        jsonEncode({'installationId': synced.registration.installationId}),
      );
      await _store.remove(syncedKey);
    }
    await sync();
  }

  /// Device settings changed. Only the given values change.
  Future<void> update({
    String? locale,
    String? timezone,
    String? appVersion,
    bool? discreet,
    bool? pushEnabled,
  }) {
    _locale = locale ?? _locale;
    _timezone = timezone ?? _timezone;
    _appVersion = appVersion ?? _appVersion;
    _discreet = discreet ?? _discreet;
    _pushEnabled = pushEnabled ?? _pushEnabled;
    return sync();
  }

  /// Runs a sync now (or once more after the running one).
  ///
  /// Completes after the first attempt, or as soon as the sync has to wait
  /// before a retry; the retries continue in the background (see
  /// [whenIdle]). So `init`, sign-in and sign-out never wait on backoff
  /// while the backend is unreachable.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _settled!.future;
    }
    final settled = Completer<void>();
    _settled = settled;
    _running = _loop().whenComplete(() {
      if (!settled.isCompleted) settled.complete();
    });
    return settled.future;
  }

  /// Completes when no sync is running, retries included.
  Future<void> whenIdle() async {
    while (_running != null) {
      await _running;
    }
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        await _runOnce();
      } while (_again);
    } on Object catch (error, stackTrace) {
      _observer.log(
        NotificationLogLevel.error,
        'device sync failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _running = null;
    }
  }

  Future<void> _runOnce() async {
    final registrar = _registrar;
    if (registrar == null) return;
    final desired = this.desired;

    final pending = await _store.getString(pendingUnregisterKey);
    if (pending != null) {
      final json = jsonDecode(pending) as Map<String, Object?>;
      final pendingId = json['installationId']! as String;
      // Registering the same installation for a new user moves the
      // backend row, so the old unregister is no longer needed.
      if (desired?.installationId == pendingId) {
        await _store.remove(pendingUnregisterKey);
      } else {
        final result = await _withRetry(() => registrar.unregister(pendingId));
        if (result is RegistrarRetryLater) return;
        await _store.remove(pendingUnregisterKey);
      }
    }

    if (desired == null) return;
    // The user this registration is for. If it changes while the call is
    // out (a sign-out or account switch), the answer must not be saved as
    // theirs.
    final userId = _userId;
    final synced = await _readSynced();
    final legacyToken = await _unsentLegacyToken();
    final upToDate =
        synced != null &&
        synced.userId == _userId &&
        synced.registration == desired &&
        legacyToken == null &&
        _now().difference(synced.syncedAt) < refreshAfter;
    if (upToDate) return;

    // A new installation id replaces the row of the one last accepted,
    // so the backend never holds two rows for one phone.
    final previousId = synced?.registration.installationId;
    final request = desired.replacing(
      installationId: previousId == desired.installationId ? null : previousId,
      token: legacyToken,
    );
    final result = await _withRetry(
      () => registrar.register(request),
      stillWanted: () => _userId == userId,
    );
    if (result is RegistrarOk) {
      if (legacyToken != null) {
        await _store.setString(legacyTokenSentKey, legacyToken);
      }
      if (_userId != userId) {
        // Signed out (or switched) while the backend was answering: the
        // row it just saved belongs to the previous user. Remove it, unless
        // the next run moves it to the new user.
        await _store.setString(
          pendingUnregisterKey,
          jsonEncode({'installationId': desired.installationId}),
        );
        await _store.remove(syncedKey);
        _again = true;
        return;
      }
      await _store.setString(
        syncedKey,
        jsonEncode({
          'userId': userId,
          'syncedAt': _now().toUtc().toIso8601String(),
          'registration': desired.toJson(),
        }),
      );
      _observer.log(NotificationLogLevel.info, 'device registered');
    }
  }

  Future<RegistrarResult> _withRetry(
    Future<RegistrarResult> Function() call, {
    bool Function()? stillWanted,
  }) async {
    for (var attempt = 1; ; attempt++) {
      RegistrarResult result;
      try {
        result = await call();
      } on Object catch (error, stackTrace) {
        _observer.log(
          NotificationLogLevel.warning,
          'registrar threw; treated as retry later',
          error: error,
          stackTrace: stackTrace,
        );
        result = const RegistrarRetryLater();
      }
      switch (result) {
        case RegistrarOk():
          return result;
        case RegistrarRejected(:final reason):
          _observer.log(NotificationLogLevel.warning, 'rejected: $reason');
          return result;
        case RegistrarRetryLater(:final after):
          if (attempt >= retry.maxAttempts) {
            _observer.log(
              NotificationLogLevel.warning,
              'gave up after $attempt attempts; retried on the next trigger',
            );
            return result;
          }
          // Let the caller go: the retries continue in the background.
          final settled = _settled;
          if (settled != null && !settled.isCompleted) settled.complete();
          await _sleep(after ?? retry.delayAfter(attempt, _random));
          if (stillWanted != null && !stillWanted()) {
            // The user changed during the wait; the next run sends what
            // is wanted now.
            _again = true;
            return result;
          }
      }
    }
  }

  Future<String?> _unsentLegacyToken() async {
    final token = _legacyToken;
    if (token == null) return null;
    final sent = await _store.getString(legacyTokenSentKey);
    return sent == token ? null : token;
  }

  Future<_Synced?> _readSynced() async {
    await _store.reload();
    final text = await _store.getString(syncedKey);
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return _Synced(
        userId: json['userId'] as String?,
        syncedAt: DateTime.parse(json['syncedAt']! as String),
        registration: DeviceRegistration.fromJson(
          json['registration']! as Map<String, Object?>,
        ),
      );
    } on Object {
      await _store.remove(syncedKey);
      return null;
    }
  }
}

class _Synced {
  const _Synced({
    required this.userId,
    required this.syncedAt,
    required this.registration,
  });

  final String? userId;
  final DateTime syncedAt;
  final DeviceRegistration registration;
}
