import 'package:meta/meta.dart';
import 'package:notiflow/src/config/foreground_policy.dart';
import 'package:notiflow/src/config/type_lookup.dart';
import 'package:notiflow/src/payload/notification_payload.dart';

/// How much a channel may interrupt.
enum KitImportance {
  /// No sound or heads-up.
  low,

  /// Sound, no heads-up.
  normal,

  /// Sound and heads-up.
  high,
}

/// How a message type is drawn.
enum KitStyle {
  /// Title and body; the image when there is one, else the full text.
  auto,

  /// A chat: the messages of one `conversation` share one notification
  /// that lists the latest of them with their `sender`. Falls back to
  /// [auto] for messages without a `conversation`, and when discreet
  /// mode hides the text.
  messaging,
}

/// An Android notification channel, and how its notifications sound.
@immutable
class KitChannel {
  /// Creates a channel. [name] and [description] show in system settings,
  /// so pass them localized.
  const KitChannel({
    required this.id,
    required this.name,
    this.description,
    this.importance = KitImportance.normal,
    this.sound,
    this.iosSound,
    this.timeSensitive = false,
  });

  /// Reads a channel written by `toJson`.
  factory KitChannel.fromJson(Map<String, Object?> json) => KitChannel(
    id: json['id']! as String,
    name: json['name']! as String,
    description: json['description'] as String?,
    importance: KitImportance.values.byName(json['importance']! as String),
    sound: json['sound'] as String?,
    iosSound: json['iosSound'] as String?,
    timeSensitive: json['timeSensitive'] == true,
  );

  /// Stable id, shared with the server (`android.notification.channel_id`).
  final String id;

  /// Name shown in system settings.
  final String name;

  /// Description shown in system settings.
  final String? description;

  /// Default urgency of the channel.
  final KitImportance importance;

  /// Android sound: the name of a file in `res/raw` without its
  /// extension (`ding` for `res/raw/ding.mp3`). Null plays the default.
  /// Like importance, Android fixes it when the channel is created.
  final String? sound;

  /// iOS sound: a file in the app bundle (`ding.caf`). Null plays the
  /// default.
  final String? iosSound;

  /// iOS: break through Focus modes (time-sensitive). Needs the "Time
  /// Sensitive Notifications" capability in Xcode.
  final bool timeSensitive;

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'importance': importance.name,
    'sound': ?sound,
    'iosSound': ?iosSound,
    if (timeSensitive) 'timeSensitive': true,
  };
}

/// A button on a notification.
@immutable
class KitAction {
  /// Creates an action. [title] is shown on the button: pass it localized.
  const KitAction({
    required this.id,
    required this.title,
    this.opensApp = false,
    this.destructive = false,
  }) : reply = false,
       placeholder = null;

  /// A button that asks for text and sends it without opening the app,
  /// like "Reply" in a chat. The text arrives as `NotificationTap.input`.
  const KitAction.reply({
    required this.id,
    required this.title,
    this.placeholder,
  }) : reply = true,
       opensApp = false,
       destructive = false;

  /// Reads an action written by `toJson`.
  factory KitAction.fromJson(Map<String, Object?> json) => json['reply'] == true
      ? KitAction.reply(
          id: json['id']! as String,
          title: json['title']! as String,
          placeholder: json['placeholder'] as String?,
        )
      : KitAction(
          id: json['id']! as String,
          title: json['title']! as String,
          opensApp: json['opensApp'] == true,
          destructive: json['destructive'] == true,
        );

  /// Id reported back when tapped.
  final String id;

  /// Button text.
  final String title;

  /// Whether tapping opens the app (routed like a tap) or is handled in
  /// the background (reported on `Notiflow.backgroundActions`).
  final bool opensApp;

  /// Shown as destructive on iOS.
  final bool destructive;

  /// Whether the button asks for text (`KitAction.reply`).
  final bool reply;

  /// Hint shown in the empty text field of a reply.
  final String? placeholder;

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'opensApp': opensApp,
    'destructive': destructive,
    if (reply) 'reply': true,
    'placeholder': ?placeholder,
  };
}

/// Lock-screen privacy defaults.
@immutable
class PrivacyDefaults {
  /// Creates the defaults. The texts are keyed by language code.
  const PrivacyDefaults({
    required this.genericTitle,
    required this.genericBody,
    this.level = PrivacyLevel.private,
  });

  /// Reads defaults written by `toJson`.
  factory PrivacyDefaults.fromJson(Map<String, Object?> json) =>
      PrivacyDefaults(
        level: PrivacyLevel.values.byName(json['level']! as String),
        genericTitle: _strings(json['genericTitle']),
        genericBody: _strings(json['genericBody']),
      );

  /// Privacy of messages that don't name one.
  final PrivacyLevel level;

  /// Generic title per language, e.g. `{'ar': 'سواء', 'en': 'SWAA'}`. Used
  /// instead of the real text for private messages in discreet mode.
  final Map<String, String> genericTitle;

  /// Generic body per language.
  final Map<String, String> genericBody;

  /// The generic title for [locale] (`ar`, `ar-EG`, …).
  String titleFor(String locale) => _pick(genericTitle, locale);

  /// The generic body for [locale].
  String bodyFor(String locale) => _pick(genericBody, locale);

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'level': level.name,
    'genericTitle': genericTitle,
    'genericBody': genericBody,
  };

  static String _pick(Map<String, String> texts, String locale) =>
      texts[locale] ??
      texts[locale.split(RegExp('[-_]')).first] ??
      (texts.isEmpty ? '' : texts.values.first);
}

Map<String, String> _strings(Object? json) => {
  for (final entry in (json! as Map<String, Object?>).entries)
    entry.key: entry.value! as String,
};

/// Everything the kit needs to know about the app.
///
/// It throws `ArgumentError` when channels don't add up, so a mistake
/// shows on the first run instead of as a missing notification.
class NotificationConfig {
  /// Creates the configuration.
  NotificationConfig({
    required List<KitChannel> channels,
    required this.defaultChannelId,
    required this.privacy,
    Map<String, String> channelByType = const {},
    Map<String, List<KitAction>> actionsByType = const {},
    Map<String, KitStyle> stylesByType = const {},
    this.foreground = const ForegroundPolicy(),
    this.androidSmallIcon = 'ic_stat_notify',
    this.selfName = 'You',
  }) : channels = List.unmodifiable(channels),
       channelByType = Map.unmodifiable(channelByType),
       actionsByType = Map.unmodifiable(actionsByType),
       stylesByType = Map.unmodifiable(stylesByType) {
    final ids = <String>{};
    for (final channel in this.channels) {
      if (!ids.add(channel.id)) {
        throw ArgumentError.value(channel.id, 'channels', 'duplicate id');
      }
    }
    if (!ids.contains(defaultChannelId)) {
      throw ArgumentError.value(
        defaultChannelId,
        'defaultChannelId',
        'not one of the channels',
      );
    }
    for (final entry in this.channelByType.entries) {
      if (!ids.contains(entry.value)) {
        throw ArgumentError.value(
          entry.value,
          'channelByType[${entry.key}]',
          'not one of the channels',
        );
      }
    }
  }

  /// Reads a configuration written by `toJson`.
  factory NotificationConfig.fromJson(Map<String, Object?> json) {
    final foreground = json['foreground']! as Map<String, Object?>;
    final actions = json['actionsByType']! as Map<String, Object?>;
    return NotificationConfig(
      channels: [
        for (final channel in json['channels']! as List<Object?>)
          KitChannel.fromJson(channel! as Map<String, Object?>),
      ],
      defaultChannelId: json['defaultChannelId']! as String,
      privacy: PrivacyDefaults.fromJson(
        json['privacy']! as Map<String, Object?>,
      ),
      channelByType: _strings(json['channelByType']),
      actionsByType: {
        for (final entry in actions.entries)
          entry.key: [
            for (final action in entry.value! as List<Object?>)
              KitAction.fromJson(action! as Map<String, Object?>),
          ],
      },
      foreground: ForegroundPolicy(
        fallback: ForegroundMode.values.byName(
          foreground['fallback']! as String,
        ),
        byType: {
          for (final entry in _strings(foreground['byType']).entries)
            entry.key: ForegroundMode.values.byName(entry.value),
        },
      ),
      stylesByType: {
        for (final entry in _strings(
          json['stylesByType'] ?? const <String, Object?>{},
        ).entries)
          entry.key: KitStyle.values.byName(entry.value),
      },
      androidSmallIcon: json['androidSmallIcon']! as String,
      selfName: json['selfName'] as String? ?? 'You',
    );
  }

  /// The app's channels.
  final List<KitChannel> channels;

  /// Channel for messages that name none (or an unknown one).
  final String defaultChannelId;

  /// Channel per message type or type prefix.
  final Map<String, String> channelByType;

  /// Buttons per message type or type prefix. The matching key is also
  /// the iOS category id, so the server sends it as `aps.category`.
  final Map<String, List<KitAction>> actionsByType;

  /// What happens to messages while the app is open.
  final ForegroundPolicy foreground;

  /// Lock-screen privacy.
  final PrivacyDefaults privacy;

  /// How messages are drawn, per message type or type prefix. Types
  /// not listed use `KitStyle.auto`.
  final Map<String, KitStyle> stylesByType;

  /// Android drawable for the status bar (white on transparent).
  final String androidSmallIcon;

  /// How the user is named in a conversation they replied to (pass it
  /// localized).
  final String selfName;

  /// The channel [payload] goes to: the one it names, else the one for
  /// its type, else the default.
  KitChannel channelFor(NotificationPayload payload) =>
      _channel(payload.channelId) ??
      _channel(lookupByType(channelByType, payload.type)) ??
      _channel(defaultChannelId)!;

  /// The iOS category (the matching `actionsByType` key) for [type].
  String? categoryFor(String type) => matchingTypeKey(actionsByType, type);

  /// The style for messages of [type].
  KitStyle styleFor(String type) =>
      lookupByType(stylesByType, type) ?? KitStyle.auto;

  /// The buttons for messages of [type].
  List<KitAction> actionsFor(String type) =>
      lookupByType(actionsByType, type) ?? const [];

  /// JSON for the background isolate.
  Map<String, Object?> toJson() => {
    'channels': [for (final channel in channels) channel.toJson()],
    'defaultChannelId': defaultChannelId,
    'channelByType': channelByType,
    'actionsByType': {
      for (final entry in actionsByType.entries)
        entry.key: [for (final action in entry.value) action.toJson()],
    },
    'foreground': {
      'fallback': foreground.fallback.name,
      'byType': {
        for (final entry in foreground.byType.entries)
          entry.key: entry.value.name,
      },
    },
    'privacy': privacy.toJson(),
    'stylesByType': {
      for (final entry in stylesByType.entries) entry.key: entry.value.name,
    },
    'androidSmallIcon': androidSmallIcon,
    'selfName': selfName,
  };

  KitChannel? _channel(String? id) {
    if (id == null) return null;
    for (final channel in channels) {
      if (channel.id == id) return channel;
    }
    return null;
  }
}
