import 'dart:convert';

import 'package:notification_kit/src/display/display_decider.dart';
import 'package:notification_kit/src/display/seen_messages.dart';
import 'package:notification_kit/src/observability/notification_observer.dart';
import 'package:notification_kit/src/payload/payload_parser.dart';
import 'package:notification_kit/src/platform/local_notifications_gateway.dart';
import 'package:notification_kit/src/platform/messaging_gateway.dart';

/// The path every incoming push takes, in the app and in the background
/// isolate: parse, de-dup, decide, display, report.
class MessagePipeline {
  /// Creates the pipeline.
  MessagePipeline({
    required this._decider,
    required this._seen,
    required this._local,
    required this._observer,
    this._parser = const PayloadParser(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DisplayDecider _decider;
  final SeenMessages _seen;
  final LocalNotificationsGateway _local;
  final NotificationObserver _observer;
  final PayloadParser _parser;
  final DateTime Function() _now;

  /// Handles [message] and returns what was decided.
  Future<DisplayDecision> handle(
    KitRemoteMessage message, {
    required bool inForeground,
    required bool discreet,
    required String locale,
  }) async {
    final parsed = _parser.parse(
      message.data,
      fallbackId: message.messageId,
      title: message.title,
      body: message.body,
      imageUrl: message.imageUrl,
    );
    for (final warning in parsed.warnings) {
      _observer.log(
        NotificationLogLevel.warning,
        'payload ${message.messageId}: $warning',
      );
    }
    final payload = parsed.payload;
    if (payload == null) {
      _event(
        NotificationEventKind.dropped,
        message.messageId,
        null,
        DropReason.invalid,
      );
      return const Drop(DropReason.invalid);
    }
    _event(NotificationEventKind.received, payload.id, payload.type);

    final decision = _decider.decide(
      payload,
      inForeground: inForeground,
      shownBySystem: message.hasNotification && !inForeground,
      isNew: await _seen.markIfNew(payload.id),
      discreet: discreet,
      now: _now(),
      locale: locale,
    );
    switch (decision) {
      case ShowNotification():
        await _local.show(decision, payload: jsonEncode(payload.toData()));
        _event(NotificationEventKind.displayed, payload.id, payload.type);
      case LeftToSystem():
        _event(NotificationEventKind.displayed, payload.id, payload.type);
      case Drop(:final reason):
        _event(NotificationEventKind.dropped, payload.id, payload.type, reason);
      case ForwardToApp():
        break;
    }
    return decision;
  }

  void _event(
    NotificationEventKind kind,
    String? id,
    String? type, [
    DropReason? reason,
  ]) => _observer.onEvent(
    NotificationEvent(kind, messageId: id, type: type, dropReason: reason),
  );
}
