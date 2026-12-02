import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:notiflow/src/platform/key_value_store.dart';

/// One line of a conversation-style notification.
@immutable
class ConversationMessage {
  /// Creates a line. A null [sender] means the user (a reply).
  const ConversationMessage({
    required this.text,
    required this.at,
    this.sender,
  });

  /// Reads a line written by `toJson`.
  factory ConversationMessage.fromJson(Map<String, Object?> json) =>
      ConversationMessage(
        text: json['text']! as String,
        at: DateTime.parse(json['at']! as String),
        sender: json['sender'] as String?,
      );

  /// The message text.
  final String text;

  /// When it arrived.
  final DateTime at;

  /// Who wrote it; null for the user.
  final String? sender;

  /// JSON for the store.
  Map<String, Object?> toJson() => {
    'text': text,
    'at': at.toUtc().toIso8601String(),
    'sender': ?sender,
  };

  @override
  bool operator ==(Object other) =>
      other is ConversationMessage &&
      other.text == text &&
      other.at == at &&
      other.sender == sender;

  @override
  int get hashCode => Object.hash(text, at, sender);
}

/// The latest messages of each conversation that has a notification on
/// screen, so a new message can redraw it with the earlier ones. Kept in
/// the `KeyValueStore`, so the background isolate and the app share it.
class ConversationStore {
  /// Creates a store that keeps the last [capacity] messages per
  /// conversation.
  ConversationStore(this._store, {this.capacity = 6})
    : assert(capacity > 0, 'capacity must be positive');

  final KeyValueStore _store;

  /// Messages kept per conversation; the oldest go first.
  final int capacity;

  /// Appends [message] to [conversation] and returns the lines to show,
  /// oldest first.
  Future<List<ConversationMessage>> add(
    String conversation,
    ConversationMessage message,
  ) async {
    final next = [...await read(conversation), message];
    final kept = next.length > capacity
        ? next.sublist(next.length - capacity)
        : next;
    await _store.setStringList(_key(conversation), [
      for (final line in kept) jsonEncode(line.toJson()),
    ]);
    return kept;
  }

  /// The lines kept for [conversation], oldest first.
  Future<List<ConversationMessage>> read(String conversation) async {
    await _store.reload();
    final raw = await _store.getStringList(_key(conversation)) ?? const [];
    final lines = <ConversationMessage>[];
    for (final text in raw) {
      try {
        lines.add(
          ConversationMessage.fromJson(
            jsonDecode(text) as Map<String, Object?>,
          ),
        );
      } on Object {
        // A corrupt line is skipped, not fatal.
      }
    }
    return lines;
  }

  /// Forgets [conversation] (the user read it).
  Future<void> clear(String conversation) => _store.remove(_key(conversation));

  static String _key(String conversation) => 'notiflow.conv.$conversation';
}
