import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:notiflow/src/background/background_entry.dart';
import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/display/local_id.dart';
import 'package:notiflow/src/payload/notification_payload.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:timezone/timezone.dart' as tz;

/// `LocalNotificationsGateway` on flutter_local_notifications.
class FlnGateway implements LocalNotificationsGateway {
  /// Creates the gateway.
  FlnGateway([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// Largest image attached to a notification (FCM's own limit).
  static const int maxImageBytes = 1024 * 1024;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> initialize({
    required NotificationConfig config,
    required void Function(LocalResponse response) onResponse,
  }) async {
    _selfName = config.selfName;
    await _plugin.initialize(
      settings: InitializationSettings(
        android: AndroidInitializationSettings(config.androidSmallIcon),
        iOS: DarwinInitializationSettings(
          // Permission is asked through firebase_messaging, in context.
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          notificationCategories: [
            for (final entry in config.actionsByType.entries)
              DarwinNotificationCategory(
                entry.key,
                actions: [
                  for (final action in entry.value) _darwinAction(action),
                ],
              ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: (response) => onResponse(
        LocalResponse(
          payload: response.payload,
          actionId: response.actionId,
          input: response.input,
        ),
      ),
      onDidReceiveBackgroundNotificationResponse: notiflowBackgroundResponse,
    );
  }

  @override
  Future<void> createChannels(List<KitChannel> channels) async {
    final android = _android;
    if (android == null) return;
    for (final channel in channels) {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          channel.id,
          channel.name,
          description: channel.description,
          importance: _importance(channel.importance),
          sound: _androidSound(channel),
        ),
      );
    }
  }

  @override
  Future<LocalResponse?> launchResponse() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details == null || !details.didNotificationLaunchApp) return null;
    if (response == null) return null;
    return LocalResponse(
      payload: response.payload,
      actionId: response.actionId,
      input: response.input,
    );
  }

  @override
  Future<void> show(
    ShowNotification decision, {
    required String payload,
  }) async {
    final messaging =
        decision.style == KitStyle.messaging &&
        decision.conversation.isNotEmpty;
    final image = messaging ? null : await _download(decision.payload.imageUrl);
    final channel = decision.channel;
    // A conversation is its own thread; otherwise the sender's group.
    final group = messaging
        ? decision.payload.conversation
        : decision.payload.group;
    await _plugin.show(
      id: decision.localId,
      title: decision.title,
      body: decision.body,
      payload: payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: _importance(decision.importance),
          priority: _priority(decision.importance),
          sound: _androidSound(channel),
          visibility: switch (decision.privacy) {
            PrivacyLevel.public => NotificationVisibility.public,
            PrivacyLevel.private => NotificationVisibility.private,
            PrivacyLevel.secret => NotificationVisibility.secret,
          },
          groupKey: group,
          onlyAlertOnce: decision.quiet,
          silent: decision.quiet,
          category: messaging ? AndroidNotificationCategory.message : null,
          styleInformation: messaging
              ? _messagingStyle(decision)
              : image == null
              ? BigTextStyleInformation(decision.body)
              : BigPictureStyleInformation(FilePathAndroidBitmap(image)),
          actions: [
            for (final action in decision.actions) _androidAction(action),
          ],
        ),
        iOS: DarwinNotificationDetails(
          threadIdentifier: group,
          categoryIdentifier: decision.category,
          sound: channel.iosSound,
          presentSound: !decision.quiet,
          interruptionLevel: channel.timeSensitive
              ? InterruptionLevel.timeSensitive
              : decision.importance == KitImportance.low
              ? InterruptionLevel.passive
              : InterruptionLevel.active,
          attachments: [if (image != null) DarwinNotificationAttachment(image)],
        ),
      ),
    );
    if (!messaging && group != null) await _summarize(group, channel);
  }

  @override
  Future<void> cancelConversation(String conversation) =>
      cancel(localNotificationId('conv:$conversation'));

  /// Android doesn't bundle a group by itself on every version: once two
  /// of a group's notifications are on screen, post a summary for them.
  Future<void> _summarize(String group, KitChannel channel) async {
    final android = _android;
    if (android == null) return;
    final summaryId = localNotificationId('group:$group');
    final members = [
      for (final active in await android.getActiveNotifications())
        if (active.groupKey == group && active.id != summaryId) active,
    ];
    if (members.length < 2) return;
    await _plugin.show(
      id: summaryId,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          groupKey: group,
          setAsGroupSummary: true,
          onlyAlertOnce: true,
          styleInformation: InboxStyleInformation([
            for (final member in members) member.title ?? member.body ?? '',
          ]),
        ),
      ),
    );
  }

  AndroidNotificationAction _androidAction(KitAction action) =>
      AndroidNotificationAction(
        action.id,
        action.title,
        showsUserInterface: action.opensApp,
        inputs: [
          if (action.reply)
            AndroidNotificationActionInput(label: action.placeholder),
        ],
      );

  static DarwinNotificationAction _darwinAction(KitAction action) {
    final options = {
      if (action.opensApp) DarwinNotificationActionOption.foreground,
      if (action.destructive) DarwinNotificationActionOption.destructive,
    };
    return action.reply
        ? DarwinNotificationAction.text(
            action.id,
            action.title,
            buttonTitle: action.title,
            placeholder: action.placeholder,
            options: options,
          )
        : DarwinNotificationAction.plain(
            action.id,
            action.title,
            options: options,
          );
  }

  MessagingStyleInformation _messagingStyle(ShowNotification decision) {
    final title = decision.payload.conversationTitle;
    return MessagingStyleInformation(
      Person(key: 'self', name: _selfName),
      conversationTitle: title,
      groupConversation: title != null,
      messages: [
        for (final line in decision.conversation)
          Message(
            line.text,
            line.at.toLocal(),
            line.sender == null
                ? null
                : Person(key: line.sender, name: line.sender),
          ),
      ],
    );
  }

  String _selfName = 'You';

  static AndroidNotificationSound? _androidSound(KitChannel channel) {
    final sound = channel.sound;
    return sound == null ? null : RawResourceAndroidNotificationSound(sound);
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required KitChannel channel,
    required String payload,
    required ScheduleMode mode,
    required RepeatRule repeat,
  }) => _plugin.zonedSchedule(
    id: id,
    scheduledDate: tz.TZDateTime(
      tz.local,
      at.year,
      at.month,
      at.day,
      at.hour,
      at.minute,
    ),
    title: title,
    body: body,
    payload: payload,
    androidScheduleMode: mode == ScheduleMode.exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle,
    matchDateTimeComponents: switch (repeat) {
      RepeatRule.none => null,
      RepeatRule.daily => DateTimeComponents.time,
      RepeatRule.weekly => DateTimeComponents.dayOfWeekAndTime,
    },
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        channel.name,
        channelDescription: channel.description,
        importance: _importance(channel.importance),
        priority: _priority(channel.importance),
        visibility: NotificationVisibility.private,
        sound: _androidSound(channel),
        styleInformation: BigTextStyleInformation(body),
      ),
      iOS: DarwinNotificationDetails(sound: channel.iosSound),
    ),
  );

  @override
  Future<bool> canScheduleExact() async {
    final android = _android;
    if (android == null) return true;
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> openSettings() async {
    await _plugin.openAppNotificationSettings();
  }

  /// Downloads an image to a temporary file, or returns null on any
  /// problem (the notification is then shown without it).
  static Future<String?> _download(String? url) async {
    if (url == null) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 5))) {
        bytes.add(chunk);
        if (bytes.length > maxImageBytes) return null;
      }
      final name = Uri.parse(url).pathSegments.lastOrNull ?? 'image.jpg';
      final file = File(
        '${Directory.systemTemp.path}/nk_${url.hashCode.abs()}_$name',
      );
      await file.writeAsBytes(bytes.takeBytes(), flush: true);
      return file.path;
    } on Object catch (error) {
      debugPrint('notiflow: image not attached ($error)');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Importance _importance(KitImportance importance) =>
      switch (importance) {
        KitImportance.low => Importance.low,
        KitImportance.normal => Importance.defaultImportance,
        KitImportance.high => Importance.high,
      };

  static Priority _priority(KitImportance importance) => switch (importance) {
    KitImportance.low => Priority.low,
    KitImportance.normal => Priority.defaultPriority,
    KitImportance.high => Priority.high,
  };
}
