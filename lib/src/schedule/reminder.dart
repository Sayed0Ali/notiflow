import 'package:meta/meta.dart';
import 'package:notification_kit/src/payload/notification_payload.dart';
import 'package:notification_kit/src/platform/local_notifications_gateway.dart';

/// A notification the app schedules on the device.
@immutable
class Reminder {
  const Reminder._({
    required this.id,
    required this.title,
    required this.body,
    required this.repeat,
    required this.hour,
    required this.minute,
    this.weekday,
    this.date,
    this.type = 'reminder',
    this.route,
    this.channelId,
    this.privacy,
  });

  /// Every day at [hour]:[minute], local time.
  factory Reminder.daily({
    required String id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    String type = 'reminder',
    String? route,
    String? channelId,
    PrivacyLevel? privacy,
  }) => Reminder._(
    id: id,
    title: title,
    body: body,
    repeat: RepeatRule.daily,
    hour: hour,
    minute: minute,
    type: type,
    route: route,
    channelId: channelId,
    privacy: privacy,
  );

  /// Every week on [weekday] (`DateTime.monday` … `DateTime.sunday`).
  factory Reminder.weekly({
    required String id,
    required String title,
    required String body,
    required int weekday,
    required int hour,
    required int minute,
    String type = 'reminder',
    String? route,
    String? channelId,
    PrivacyLevel? privacy,
  }) => Reminder._(
    id: id,
    title: title,
    body: body,
    repeat: RepeatRule.weekly,
    hour: hour,
    minute: minute,
    weekday: weekday,
    type: type,
    route: route,
    channelId: channelId,
    privacy: privacy,
  );

  /// Once, at the local wall-clock time [at].
  factory Reminder.once({
    required String id,
    required String title,
    required String body,
    required DateTime at,
    String type = 'reminder',
    String? route,
    String? channelId,
    PrivacyLevel? privacy,
  }) => Reminder._(
    id: id,
    title: title,
    body: body,
    repeat: RepeatRule.none,
    hour: at.hour,
    minute: at.minute,
    date: DateTime(at.year, at.month, at.day),
    type: type,
    route: route,
    channelId: channelId,
    privacy: privacy,
  );

  /// Reads a reminder written by `toJson`.
  factory Reminder.fromJson(Map<String, Object?> json) {
    final date = json['date'] as String?;
    return Reminder._(
      id: json['id']! as String,
      title: json['title']! as String,
      body: json['body']! as String,
      repeat: RepeatRule.values.byName(json['repeat']! as String),
      hour: json['hour']! as int,
      minute: json['minute']! as int,
      weekday: json['weekday'] as int?,
      date: date == null ? null : DateTime.parse(date),
      type: json['type']! as String,
      route: json['route'] as String?,
      channelId: json['channel'] as String?,
      privacy: switch (json['privacy']) {
        final String name => PrivacyLevel.values.byName(name),
        _ => null,
      },
    );
  }

  /// The app's id for this reminder.
  final String id;

  /// Title (shown unless discreet mode replaces it).
  final String title;

  /// Body.
  final String body;

  /// How it repeats.
  final RepeatRule repeat;

  /// Hour, 0–23, local time.
  final int hour;

  /// Minute, 0–59.
  final int minute;

  /// Day of the week for weekly reminders.
  final int? weekday;

  /// Day for one-off reminders.
  final DateTime? date;

  /// Message type, for the channel, policy and routing.
  final String type;

  /// Deep link opened on tap.
  final String? route;

  /// Android channel; default from the type.
  final String? channelId;

  /// Privacy; default from the configuration.
  final PrivacyLevel? privacy;

  /// The payload stored with the notification and routed on tap.
  NotificationPayload get payload => NotificationPayload(
    id: 'reminder.$id',
    type: type,
    route: route,
    channelId: channelId,
    privacy: privacy,
    title: title,
    body: body,
  );

  /// The next local wall-clock time after [now], or null for a one-off
  /// reminder whose time has passed.
  DateTime? nextAfter(DateTime now) {
    switch (repeat) {
      case RepeatRule.none:
        final day = date!;
        final at = DateTime(day.year, day.month, day.day, hour, minute);
        return at.isAfter(now) ? at : null;
      case RepeatRule.daily:
        final today = DateTime(now.year, now.month, now.day, hour, minute);
        return today.isAfter(now)
            ? today
            : DateTime(now.year, now.month, now.day + 1, hour, minute);
      case RepeatRule.weekly:
        final days = (weekday! - now.weekday) % 7;
        final at = DateTime(now.year, now.month, now.day + days, hour, minute);
        return at.isAfter(now)
            ? at
            : DateTime(at.year, at.month, at.day + 7, hour, minute);
    }
  }

  /// JSON for storage, to reschedule after a time-zone change.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'repeat': repeat.name,
    'hour': hour,
    'minute': minute,
    'weekday': weekday,
    'date': date?.toIso8601String(),
    'type': type,
    'route': route,
    'channel': channelId,
    'privacy': privacy?.name,
  };
}
