import 'package:meta/meta.dart';
import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/display_decider.dart';

/// A tap on (or an action of) a notification the kit displayed.
@immutable
class LocalResponse {
  /// Creates a response.
  const LocalResponse({required this.payload, this.actionId, this.input});

  /// The JSON payload stored with the notification.
  final String? payload;

  /// The button tapped, or null for the notification itself.
  final String? actionId;

  /// Text the user typed into a reply button, if any.
  final String? input;
}

/// How exact a scheduled notification will be.
enum ScheduleMode {
  /// At the minute.
  exact,

  /// Within a window the system picks (usually minutes on Android).
  inexact,
}

/// When a scheduled notification repeats.
enum RepeatRule {
  /// Once.
  none,

  /// Every day at the same time.
  daily,

  /// Every week on the same day and time.
  weekly,
}

/// flutter_local_notifications, as the kit uses it.
abstract interface class LocalNotificationsGateway {
  /// Initializes the plugin. [onResponse] gets taps while the app runs;
  /// buttons handled without opening the app go to the kit's background
  /// entry point.
  Future<void> initialize({
    required NotificationConfig config,
    required void Function(LocalResponse response) onResponse,
  });

  /// Creates (or renames) the Android channels.
  Future<void> createChannels(List<KitChannel> channels);

  /// The tap that launched the app, if a kit notification did.
  Future<LocalResponse?> launchResponse();

  /// Displays [decision], with [payload] stored for the tap.
  Future<void> show(ShowNotification decision, {required String payload});

  /// Schedules a notification at [at] (a local wall-clock time in the
  /// device's zone).
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
    required KitChannel channel,
    required String payload,
    required ScheduleMode mode,
    required RepeatRule repeat,
  });

  /// Whether exact alarms are allowed (always true off Android).
  Future<bool> canScheduleExact();

  /// Cancels notification [id].
  Future<void> cancel(int id);

  /// Cancels the notification of [conversation], if one is shown.
  Future<void> cancelConversation(String conversation);

  /// Opens the system notification settings for the app.
  Future<void> openSettings();
}
