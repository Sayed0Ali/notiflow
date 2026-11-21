import 'package:flutter_test/flutter_test.dart';
import 'package:notification_kit/notification_kit.dart';
import 'package:notification_kit/src/display/local_id.dart';
import 'package:notification_kit/src/platform/local_notifications_gateway.dart';

import '../support/fakes.dart';
import '../support/memory_key_value_store.dart';

void main() {
  // Saturday 21 Nov 2026, 10:30 local.
  final now = DateTime(2026, 11, 21, 10, 30);

  group('Reminder.nextAfter', () {
    test('daily: later today, else tomorrow', () {
      Reminder daily(int h, int m) =>
          Reminder.daily(id: 'd', title: 't', body: 'b', hour: h, minute: m);
      expect(daily(21, 0).nextAfter(now), DateTime(2026, 11, 21, 21));
      expect(daily(10, 30).nextAfter(now), DateTime(2026, 11, 22, 10, 30));
      expect(
        daily(8, 0).nextAfter(DateTime(2026, 12, 31, 9)),
        DateTime(2027, 1, 1, 8),
      );
    });

    test('weekly: the next matching weekday', () {
      Reminder weekly(int weekday, int hour) => Reminder.weekly(
        id: 'w',
        title: 't',
        body: 'b',
        weekday: weekday,
        hour: hour,
        minute: 0,
      );
      expect(
        weekly(DateTime.monday, 9).nextAfter(now),
        DateTime(2026, 11, 23, 9),
      );
      expect(
        weekly(DateTime.saturday, 11).nextAfter(now),
        DateTime(2026, 11, 21, 11),
      );
      expect(
        weekly(DateTime.saturday, 9).nextAfter(now),
        DateTime(2026, 11, 28, 9),
      );
    });

    test('once: its time, or null when past', () {
      Reminder once(DateTime at) =>
          Reminder.once(id: 'o', title: 't', body: 'b', at: at);
      expect(
        once(DateTime(2026, 11, 22, 7)).nextAfter(now),
        DateTime(2026, 11, 22, 7),
      );
      expect(once(DateTime(2026, 11, 21, 10)).nextAfter(now), isNull);
    });

    test('JSON round trip', () {
      final reminder = Reminder.weekly(
        id: 'w',
        title: 'Session',
        body: 'Tomorrow',
        weekday: DateTime.friday,
        hour: 18,
        minute: 15,
        type: 'session.reminder',
        route: '/bookings/1',
        privacy: PrivacyLevel.public,
      );
      final copy = Reminder.fromJson(reminder.toJson());
      expect(copy.toJson(), reminder.toJson());
    });
  });

  group('ReminderScheduler', () {
    late FakeLocal local;
    late ReminderScheduler scheduler;

    ReminderScheduler build({bool preferExact = false}) => ReminderScheduler(
      local: local,
      store: MemoryKeyValueStore(),
      config: testConfig,
      texts: (r) => (title: 'generic ${r.title}', body: r.body),
      preferExact: preferExact,
      localNow: () => now,
    );

    setUp(() {
      local = FakeLocal();
      scheduler = build();
    });

    test('schedules inexact by default, on the type channel', () async {
      final result = await scheduler.schedule(
        Reminder.daily(
          id: 'checkin',
          title: 'Check in',
          body: 'b',
          hour: 21,
          minute: 0,
        ),
      );
      expect(result, ScheduleResult.inexact);
      final call = local.scheduled.single;
      expect(call.id, localNotificationId('reminder.checkin'));
      expect(call.at, DateTime(2026, 11, 21, 21));
      expect(call.title, 'generic Check in');
      expect(call.repeat, RepeatRule.daily);
    });

    test('exact only when preferred and allowed', () async {
      scheduler = build(preferExact: true);
      final reminder = Reminder.daily(
        id: 'x',
        title: 't',
        body: 'b',
        hour: 22,
        minute: 0,
      );
      expect(await scheduler.schedule(reminder), ScheduleResult.inexact);
      local.exactAllowed = true;
      expect(await scheduler.schedule(reminder), ScheduleResult.exact);
      expect(local.scheduled.last.mode, ScheduleMode.exact);
    });

    test('a past one-off is not scheduled', () async {
      final result = await scheduler.schedule(
        Reminder.once(id: 'o', title: 't', body: 'b', at: DateTime(2020)),
      );
      expect(result, ScheduleResult.inPast);
      expect(local.scheduled, isEmpty);
    });

    test('keeps a list for rescheduling, and cancel forgets', () async {
      Reminder daily(String id) =>
          Reminder.daily(id: id, title: 't', body: 'b', hour: 20, minute: 0);
      await scheduler.schedule(daily('a'));
      await scheduler.schedule(daily('b'));
      await scheduler.schedule(daily('a'));
      expect((await scheduler.scheduled()).map((r) => r.id), ['b', 'a']);

      await scheduler.cancel('a');
      expect(local.cancelled.single, localNotificationId('reminder.a'));
      expect((await scheduler.scheduled()).map((r) => r.id), ['b']);

      local.scheduled.clear();
      await scheduler.rescheduleAll();
      expect(local.scheduled, hasLength(1));
    });
  });
}
