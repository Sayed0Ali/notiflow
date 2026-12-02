import 'dart:convert';

import 'package:meta/meta.dart';

/// How urgent a notification is.
enum NotificationPriority {
  /// Quiet: no sound, low in the notification shade.
  low,

  /// The platform default.
  normal,

  /// Heads-up on Android, time-sensitive on iOS.
  high,
}

/// Who may read a notification's text.
enum PrivacyLevel {
  /// Shown everywhere, the lock screen included.
  public,

  /// Shown when unlocked; the lock screen gets generic text.
  private,

  /// Never displayed by the kit; only delivered to the app.
  secret,
}

/// A notification payload in schema version 1.
///
/// Every field comes from the message's `data` map (FCM carries strings
/// only). Build one with `PayloadParser`, which never throws.
@immutable
class NotificationPayload {
  /// Creates a payload. Prefer `PayloadParser.parse` for incoming data.
  const NotificationPayload({
    required this.id,
    required this.type,
    this.version = 1,
    this.route,
    this.params = const {},
    this.channelId,
    this.priority,
    this.privacy,
    this.title,
    this.body,
    this.imageUrl,
    this.group,
    this.collapseKey,
    this.expiresAt,
    this.sender,
    this.conversation,
    this.conversationTitle,
    this.extras = const {},
  });

  /// Schema version the sender used (`v`).
  final int version;

  /// Unique message id (`id`): the de-dup key.
  final String id;

  /// App-defined, dot-separated kind, e.g. `booking.updated` (`type`).
  final String type;

  /// Deep link to open on tap (`route`), validated by the app.
  final String? route;

  /// Extra values for the route or screen (`params`).
  final Map<String, String> params;

  /// Android channel requested by the sender (`channel`).
  final String? channelId;

  /// Requested urgency (`priority`); null means the channel's.
  final NotificationPriority? priority;

  /// Requested privacy (`privacy`); null means the app's default.
  final PrivacyLevel? privacy;

  /// Title, already localized by the sender.
  final String? title;

  /// Body text, already localized by the sender.
  final String? body;

  /// https URL of an image to attach (`image`).
  final String? imageUrl;

  /// Android group key / iOS thread id (`group`).
  final String? group;

  /// Replaces an earlier notification with the same key (`collapse`).
  final String? collapseKey;

  /// After this moment the message is dropped (`expiresAt`, UTC).
  final DateTime? expiresAt;

  /// Who sent a chat message (`sender`): shown as the author in a
  /// conversation-style notification.
  final String? sender;

  /// The chat this message belongs to (`conversation`). Messages of one
  /// conversation share one notification.
  final String? conversation;

  /// Name of a group chat (`conversationTitle`).
  final String? conversationTitle;

  /// Keys the schema doesn't know, kept as sent.
  final Map<String, String> extras;

  /// The key a displayed notification is stored under: a newer message
  /// with the same key replaces it.
  String get displayKey => collapseKey ?? id;

  /// Whether there is any text to display.
  bool get hasText =>
      (title?.isNotEmpty ?? false) || (body?.isNotEmpty ?? false);

  /// Whether the message is past its `expiresAt` at [now].
  bool isExpiredAt(DateTime now) {
    final expiry = expiresAt;
    return expiry != null && !now.isBefore(expiry);
  }

  /// The payload as a schema-v1 `data` map, e.g. to store it in a local
  /// notification and read it back on tap.
  Map<String, String> toData() => {
    ...extras,
    'v': '$version',
    'id': id,
    'type': type,
    'route': ?route,
    if (params.isNotEmpty) 'params': jsonEncode(params),
    'channel': ?channelId,
    'priority': ?priority?.name,
    'privacy': ?privacy?.name,
    'title': ?title,
    'body': ?body,
    'image': ?imageUrl,
    'group': ?group,
    'collapse': ?collapseKey,
    'expiresAt': ?expiresAt?.toUtc().toIso8601String(),
    'sender': ?sender,
    'conversation': ?conversation,
    'conversationTitle': ?conversationTitle,
  };
}
