/// App-agnostic push and local notifications for Flutter.
///
/// Start with `Notiflow.instance`. Only this file is public API;
/// everything under `src/` may change between versions.
library;

export 'src/background/background_entry.dart' show NotiflowBackgroundHandler;
export 'src/config/foreground_policy.dart';
export 'src/config/notification_config.dart';
export 'src/display/display_decider.dart' show DropReason;
export 'src/notiflow_facade.dart';
export 'src/observability/notification_observer.dart';
export 'src/payload/notification_payload.dart';
export 'src/payload/payload_parser.dart';
export 'src/platform/local_notifications_gateway.dart' show RepeatRule;
export 'src/platform/messaging_gateway.dart' show NotificationPermission;
export 'src/registration/device_registration.dart';
export 'src/registration/retry_policy.dart';
export 'src/routing/notification_tap.dart';
export 'src/schedule/reminder.dart';
export 'src/schedule/reminder_scheduler.dart'
    show ReminderScheduler, ScheduleResult;
