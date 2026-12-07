import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:notiflow/notiflow.dart';
import 'package:notiflow/src/registration/registration_sync.dart';

import '../support/fakes.dart';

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
    await sync.whenIdle();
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
    await sync.whenIdle();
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
    await sync.whenIdle();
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
      await sync.whenIdle();
      registrar.results.clear();
      registrar.unregistered.clear();

      await sync.attachUser('bob');
      expect(registrar.unregistered, isEmpty);
      expect(registrar.registered.last.installationId, 'fid-1');
      expect(storage[RegistrationSync.pendingUnregisterKey], isNull);
    },
  );

  group('replacing old rows', () {
    test('a new installation id names the one it replaces, once', () async {
      final sync = newSync();
      await sync.setInstallationId('fid-1');
      await sync.attachUser('u1');
      expect(registrar.registered.single.replacesInstallationId, isNull);

      await sync.setInstallationId('fid-2');
      final moved = registrar.registered.last;
      expect(moved.installationId, 'fid-2');
      expect(moved.replacesInstallationId, 'fid-1');
      expect(moved.toJson()['replacesInstallationId'], 'fid-1');

      now = now.add(const Duration(days: 8));
      await sync.sync();
      expect(registrar.registered.last.replacesInstallationId, isNull);
      expect(registrar.registered, hasLength(3));
    });

    test('the replaced id is kept until the backend accepts', () async {
      final sync = newSync();
      await sync.setInstallationId('fid-1');
      await sync.attachUser('u1');
      registrar.results.addAll(List.filled(8, const RegistrarRetryLater()));
      await sync.setInstallationId('fid-2');
      await sync.whenIdle();

      final restarted = newSync();
      await restarted.setInstallationId('fid-2');
      await restarted.attachUser('u1');
      expect(registrar.registered.last.replacesInstallationId, 'fid-1');
    });

    test('a legacy token is sent until accepted, then never again', () async {
      registrar.results.add(const RegistrarRetryLater());
      final sync = newSync()..setLegacyToken('old-token');
      await sync.setInstallationId('fid-1');
      await sync.attachUser('u1');
      await sync.whenIdle();
      expect(registrar.registered.map((r) => r.replacesToken), [
        'old-token',
        'old-token',
      ]);
      expect(registrar.registered.last.toJson()['replacesToken'], 'old-token');

      // The app keeps passing the stored token on every launch.
      final restarted = newSync()..setLegacyToken('old-token');
      await restarted.setInstallationId('fid-1');
      await restarted.attachUser('u1');
      expect(registrar.registered, hasLength(2));
    });

    test('a legacy token alone triggers a sync of an up-to-date row', () async {
      final sync = newSync();
      await sync.setInstallationId('fid-1');
      await sync.attachUser('u1');

      final upgraded = newSync()..setLegacyToken('old-token');
      await upgraded.setInstallationId('fid-1');
      await upgraded.attachUser('u1');
      expect(registrar.registered, hasLength(2));
      expect(registrar.registered.last.replacesToken, 'old-token');
    });

    test('nothing to replace keeps the JSON shape unchanged', () {
      const registration = DeviceRegistration(
        installationId: 'fid-1',
        platform: DevicePlatform.ios,
        locale: 'en',
        timezone: 'UTC',
        discreet: true,
        pushEnabled: true,
      );
      expect(registration.toJson().keys, isNot(contains('replacesToken')));
      final replacing = registration.replacing(
        installationId: 'fid-0',
        token: 'tok',
      );
      expect(DeviceRegistration.fromJson(replacing.toJson()), replacing);
      expect(replacing.withoutReplacements, registration);
    });
  });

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
    await sync.whenIdle();
    expect(sleeps, hasLength(1));
  });

  group('never holds the caller through a backoff', () {
    test('a sign-in returns after the first attempt; retries go on '
        'in the background', () async {
      registrar.results.addAll(List.filled(3, const RegistrarRetryLater()));
      final release = Completer<void>();
      final waits = <Duration>[];
      final sync = RegistrationSync(
        store: MemoryKeyValueStore(storage),
        platform: DevicePlatform.android,
        observer: RecordingObserver(),
        registrar: registrar,
        // A real wait: blocks until the test releases it.
        sleep: (d) {
          waits.add(d);
          return release.future;
        },
        random: Random(1),
      );
      await sync.setInstallationId('fid-1');
      await sync.attachUser('u1');
      expect(registrar.registered, hasLength(1));
      expect(waits, hasLength(1));

      release.complete();
      await sync.whenIdle();
      expect(registrar.registered, hasLength(4));
      expect(storage[RegistrationSync.syncedKey], isNotNull);
    });

    test('an unregister left by an offline sign-out does not hold the next '
        'sync', () async {
      storage[RegistrationSync.pendingUnregisterKey] =
          '{"installationId":"old"}';
      registrar.results.addAll(List.filled(8, const RegistrarRetryLater()));
      final release = Completer<void>();
      final sync = RegistrationSync(
        store: MemoryKeyValueStore(storage),
        platform: DevicePlatform.android,
        observer: RecordingObserver(),
        registrar: registrar,
        sleep: (_) => release.future,
      );
      await sync.update(locale: 'ar');
      expect(registrar.unregistered, ['old']);
      release.complete();
      await sync.whenIdle();
    });
  });

  group('the user changes while the backend is answering', () {
    test('a sign-out during the first registration removes the row', () async {
      final answer = Completer<RegistrarResult>();
      final slow = _SlowRegistrar(answer.future);
      final sync = RegistrationSync(
        store: MemoryKeyValueStore(storage),
        platform: DevicePlatform.android,
        observer: RecordingObserver(),
        registrar: slow,
        sleep: (_) async {},
      );
      await sync.setInstallationId('fid-1');
      final signIn = sync.attachUser('alice');
      await pumpEventQueue();
      final signOut = sync.detachUser();
      answer.complete(const RegistrarOk());
      await signIn;
      await signOut;
      await sync.whenIdle();

      expect(slow.unregistered, ['fid-1']);
      expect(storage[RegistrationSync.syncedKey], isNull);
      expect(storage[RegistrationSync.pendingUnregisterKey], isNull);
    });

    test('an account switch during the registration moves the row to the '
        'new user', () async {
      final answer = Completer<RegistrarResult>();
      final slow = _SlowRegistrar(answer.future);
      final sync = RegistrationSync(
        store: MemoryKeyValueStore(storage),
        platform: DevicePlatform.android,
        observer: RecordingObserver(),
        registrar: slow,
        sleep: (_) async {},
      );
      await sync.setInstallationId('fid-1');
      final alice = sync.attachUser('alice');
      await pumpEventQueue();
      final signOut = sync.detachUser();
      final bob = sync.attachUser('bob');
      answer.complete(const RegistrarOk());
      await alice;
      await signOut;
      await bob;
      await sync.whenIdle();

      expect(slow.registered, hasLength(2));
      expect(slow.unregistered, isEmpty);
      final synced = storage[RegistrationSync.syncedKey]! as String;
      expect(synced, contains('"userId":"bob"'));
    });

    test('a sign-out during a retry wait does not register the old user '
        'again', () async {
      registrar.results.add(const RegistrarRetryLater());
      final release = Completer<void>();
      final sync = RegistrationSync(
        store: MemoryKeyValueStore(storage),
        platform: DevicePlatform.android,
        observer: RecordingObserver(),
        registrar: registrar,
        sleep: (_) => release.future,
      );
      await sync.setInstallationId('fid-1');
      await sync.attachUser('alice');
      await sync.detachUser();
      release.complete();
      await sync.whenIdle();

      expect(registrar.registered, hasLength(1));
      expect(storage[RegistrationSync.syncedKey], isNull);
    });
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

class _SlowRegistrar implements DeviceRegistrar {
  _SlowRegistrar(this._first);

  final Future<RegistrarResult> _first;
  final registered = <DeviceRegistration>[];
  final unregistered = <String>[];

  @override
  Future<RegistrarResult> register(DeviceRegistration registration) async {
    registered.add(registration);
    if (registered.length > 1) return const RegistrarOk();
    final answer = await _first;
    return answer;
  }

  @override
  Future<RegistrarResult> unregister(String installationId) async {
    unregistered.add(installationId);
    return const RegistrarOk();
  }
}
