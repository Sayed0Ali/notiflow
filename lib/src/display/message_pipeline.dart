import 'dart:convert';

import 'package:notiflow/src/config/notification_config.dart';
import 'package:notiflow/src/display/conversation_store.dart';
import 'package:notiflow/src/display/display_decider.dart';
import 'package:notiflow/src/display/local_id.dart';
import 'package:notiflow/src/display/seen_messages.dart';
import 'package:notiflow/src/observability/notification_observer.dart';
import 'package:notiflow/src/payload/notification_payload.dart';
import 'package:notiflow/src/payload/payload_parser.dart';
import 'package:notiflow/src/platform/local_notifications_gateway.dart';
import 'package:notiflow/src/platform/messaging_gateway.dart';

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
    this._conversations,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DisplayDecider _decider;
  final SeenMessages _seen;
  final LocalNotificationsGateway _local;
  final NotificationObserver _observer;
  final PayloadParser _parser;
  final ConversationStore? _conversations;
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

    var decision = _decider.decide(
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
        decision = await _withConversation(decision);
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

  /// The user replied [text] from the notification of [payload]. Android
  /// shows a spinner on the notification until the app updates it, so:
  /// a conversation is redrawn quietly with the reply as its last line
  /// (from `NotificationConfig.selfName`); any other notification is
  /// removed.
  Future<void> handleReply(
    NotificationPayload payload,
    String text, {
    required bool discreet,
    required String locale,
  }) async {
    final decision = _decider.decide(
      payload,
      inForeground: false,
      shownBySystem: false,
      isNew: true,
      discreet: discreet,
      now: _now(),
      locale: locale,
    );
    final store = _conversations;
    final conversation = payload.conversation;
    if (decision is! ShowNotification ||
        decision.style != KitStyle.messaging ||
        store == null ||
        conversation == null) {
      await _local.cancel(localNotificationId(payload.displayKey));
      return;
    }
    final lines = await store.add(
      conversation,
      ConversationMessage(text: text, at: _now()),
    );
    await _local.show(
      decision.withConversation(lines, quiet: true),
      payload: jsonEncode(payload.toData()),
    );
  }

  Future<ShowNotification> _withConversation(ShowNotification decision) async {
    final store = _conversations;
    final conversation = decision.payload.conversation;
    if (decision.style != KitStyle.messaging ||
        store == null ||
        conversation == null) {
      return decision;
    }
    final lines = await store.add(
      conversation,
      ConversationMessage(
        text: decision.body,
        at: _now(),
        sender: decision.payload.sender,
      ),
    );
    return decision.withConversation(lines);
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
