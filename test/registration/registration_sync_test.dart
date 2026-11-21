import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/notification_kit.dart';
import 'package:notification_kit/src/registration/registration_sync.dart';

import '../support/fakes.dart';
import '../support/memory_key_value_store.dart';

void main() {
  late FakeRegistrar registrar;
  late Map<String, Object> storage;
  late List<Duration> sleeps;
  late DateTime now;

  RegistrationSync newSync() => RegistrationSync(
    store: MemoryKeyValueStore(storage),
    platform: DevicePlatform.android,
    observer: RecordingObserver(),
    registrar: registrar,
    now: () => now,
    sleep: (duration) async => sleeps.add(duration),
    random: Random(1),
  );

  setUp(() {
    registrar = FakeRegistrar();
    storage = {};
    sleeps = [];
    now = DateTime.utc(2026, 11, 21);
  });

  test('registers only with both a user and an installation id', () async {
    final sync = newSync();
    await sync.update(locale: 'ar', timezone: 'Africa/Cairo');
    await sync.setInstallationId('fid-1');
    expect(registrar.registered, isEmpty);

    await sync.attachUser('u1');
    final sent = registrar.registered.single;
    expect(sent.installationId, 'fid-1');
    expect(sent.locale, 'ar');
    expect(sent.timezone, 'Africa/Cairo');
    expect(sent.discreet, isTrue);
  });

  test('an unchanged registration is not sent again', () async {
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    await sync.attachUser('u1');
    await newSync().attachUser('u1');
    expect(registrar.registered, hasLength(1));
  });

  test('a change, a new id or a stale copy is sent again', () async {
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    await sync.update(locale: 'ar');
    await sync.setInstallationId('fid-2');
    now = now.add(const Duration(days: 8));
    await sync.update(locale: 'en');
    expect(registrar.registered.map((r) => r.installationId), [
      'fid-1',
      'fid-1',
      'fid-2',
      'fid-2',
    ]);
  });

  test('retries with backoff, then succeeds', () async {
    registrar.results.addAll([
      const RegistrarRetryLater(),
      const RegistrarRetryLater(after: Duration(seconds: 30)),
    ]);
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    expect(registrar.registered, hasLength(3));
    expect(sleeps, hasLength(2));
    expect(sleeps.first, lessThanOrEqualTo(const Duration(seconds: 2)));
    expect(sleeps.last, const Duration(seconds: 30));
  });

  test('gives up after max attempts and resumes on the next trigger', () async {
    registrar.results.addAll(List.filled(8, const RegistrarRetryLater()));
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    expect(registrar.registered, hasLength(8));
    await sync.sync();
    expect(registrar.registered, hasLength(9));
    await sync.sync();
    expect(registrar.registered, hasLength(9));
  });

  test('a rejection is not retried', () async {
    registrar.results.add(const RegistrarRejected('signed out'));
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    expect(registrar.registered, hasLength(1));
    expect(sleeps, isEmpty);
  });

  test('logout queues an unregister that survives a restart', () async {
    final sync = newSync();
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    registrar.results.addAll(List.filled(8, const RegistrarRetryLater()));
    await sync.detachUser();
    expect(registrar.unregistered, hasLength(8));
    expect(storage[RegistrationSync.pendingUnregisterKey], isNotNull);

    final restarted = newSync();
    await restarted.sync();
    expect(registrar.unregistered, hasLength(9));
    expect(storage[RegistrationSync.pendingUnregisterKey], isNull);
  });

  test(
    'account switch on the same phone moves the row, no unregister',
    () async {
      final sync = newSync();
      await sync.setInstallationId('fid-1');
      await sync.attachUser('alice');
      registrar.results.addAll(List.filled(8, const RegistrarRetryLater()));
      await sync.detachUser();
      registrar.results.clear();
      registrar.unregistered.clear();

      await sync.attachUser('bob');
      expect(registrar.unregistered, isEmpty);
      expect(registrar.registered.last.installationId, 'fid-1');
      expect(storage[RegistrationSync.pendingUnregisterKey], isNull);
    },
  );

  test('a registrar that throws is treated as retry later', () async {
    final sync = RegistrationSync(
      store: MemoryKeyValueStore(storage),
      platform: DevicePlatform.ios,
      observer: RecordingObserver(),
      registrar: _ThrowingRegistrar(),
      sleep: (duration) async => sleeps.add(duration),
      retry: const RetryPolicy(maxAttempts: 2),
    );
    await sync.setInstallationId('fid-1');
    await sync.attachUser('u1');
    expect(sleeps, hasLength(1));
  });

  test('RetryPolicy doubles, caps and jitters', () {
    const policy = RetryPolicy();
    final random = Random(3);
    final delays = [for (var i = 1; i <= 10; i++) policy.delayAfter(i, random)];
    expect(delays.first.inMilliseconds, inInclusiveRange(1000, 2000));
    expect(delays.last, lessThanOrEqualTo(const Duration(minutes: 5)));
    expect(delays.last, greaterThanOrEqualTo(const Duration(minutes: 2)));
  });
}

class _ThrowingRegistrar implements DeviceRegistrar {
  @override
  Future<RegistrarResult> register(DeviceRegistration registration) =>
      Future.error(StateError('offline'));

  @override
  Future<RegistrarResult> unregister(String installationId) =>
      Future.error(StateError('offline'));
}
