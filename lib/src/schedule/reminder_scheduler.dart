import 'dart:convert';

import 'package:notification_kit/src/config/notification_config.dart';
import 'package:notification_kit/src/display/local_id.dart';
import 'package:notification_kit/src/platform/key_value_store.dart';
import 'package:notification_kit/src/platform/local_notifications_gateway.dart';
import 'package:notification_kit/src/schedule/reminder.dart';
import 'package:timezone/timezone.dart' as tz;

/// How a reminder was scheduled.
enum ScheduleResult {
  /// At the minute.
  exact,

  /// Within a window the system picks (exact alarms not allowed or not
  /// wanted).
  inexact,

  /// Not scheduled: a one-off whose time has passed.
  inPast,
}

/// Schedules reminders in local time and keeps them across time-zone
/// changes. Reboots are handled by the plugin's boot receiver.
class ReminderScheduler {
  /// Creates the scheduler.
  ReminderScheduler({
    required this._local,
    required this._store,
    required this._config,
    required this._texts,
    this.preferExact = false,
    DateTime Function()? localNow,
  }) : _localNow = localNow ?? _deviceNow;

  /// Where scheduled reminders are kept.
  static const String storageKey = 'notification_kit.reminders';

  /// Use exact alarms when the system allows them.
  final bool preferExact;

  final LocalNotificationsGateway _local;
  final KeyValueStore _store;
  final NotificationConfig Function() _config;
  final ({String title, String body}) Function(Reminder) _texts;
  final DateTime Function() _localNow;

  /// Schedules (or replaces) [reminder].
  Future<ScheduleResult> schedule(Reminder reminder) async {
    final at = reminder.nextAfter(_localNow());
    if (at == null) {
      await _forget(reminder.id);
      return ScheduleResult.inPast;
    }
    final exact = preferExact && await _local.canScheduleExact();
    final texts = _texts(reminder);
    final payload = reminder.payload;
    await _local.schedule(
      id: localNotificationId(payload.id),
      at: at,
      title: texts.title,
      body: texts.body,
      channel: _config().channelFor(payload),
      payload: jsonEncode(payload.toData()),
      mode: exact ? ScheduleMode.exact : ScheduleMode.inexact,
      repeat: reminder.repeat,
    );
    final all = await scheduled();
    await _save([...all.where((r) => r.id != reminder.id), reminder]);
    return exact ? ScheduleResult.exact : ScheduleResult.inexact;
  }

  /// Cancels the reminder with [id].
  Future<void> cancel(String id) async {
    await _local.cancel(localNotificationId('reminder.$id'));
    await _forget(id);
  }

  /// The reminders scheduled through this class.
  Future<List<Reminder>> scheduled() async {
    final list = await _store.getStringList(storageKey) ?? const [];
    return [
      for (final json in list)
        Reminder.fromJson(jsonDecode(json) as Map<String, Object?>),
    ];
  }

  /// Schedules every stored reminder again: after a time-zone change, or
  /// when the texts changed (language, discreet mode).
  Future<void> rescheduleAll() async {
    for (final reminder in await scheduled()) {
      await schedule(reminder);
    }
  }

  Future<void> _forget(String id) async {
    final all = await scheduled();
    await _save(all.where((r) => r.id != id).toList());
  }

  Future<void> _save(List<Reminder> reminders) => _store.setStringList(
    storageKey,
    [for (final reminder in reminders) jsonEncode(reminder.toJson())],
  );

  static DateTime _deviceNow() {
    final now = tz.TZDateTime.now(tz.local);
    return DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    );
  }
}
