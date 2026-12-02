import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:notiflow/src/payload/notification_payload.dart';

/// The result of parsing: a payload (null when unusable) and what was
/// wrong with the input.
@immutable
class ParsedPayload {
  const ParsedPayload._(this.payload, this.warnings);

  /// The payload, or null when the input can't identify a message.
  final NotificationPayload? payload;

  /// Problems found; a valid payload can still carry warnings.
  final List<String> warnings;

  /// Whether [payload] is present.
  bool get isValid => payload != null;
}

/// Reads a message's `data` map into a `NotificationPayload`.
///
/// It never throws: bad values are dropped with a warning, and only a
/// message with no id at all is unusable.
class PayloadParser {
  /// Creates a parser for schema versions up to [supportedVersion].
  const PayloadParser({this.supportedVersion = 1});

  /// The newest schema version this parser understands.
  final int supportedVersion;

  /// Keys defined by schema v1; any other key goes to `extras`.
  static const Set<String> schemaKeys = {
    'v',
    'id',
    'type',
    'route',
    'params',
    'channel',
    'priority',
    'privacy',
    'title',
    'body',
    'image',
    'group',
    'collapse',
    'expiresAt',
    'sender',
    'conversation',
    'conversationTitle',
  };

  /// Parses [data]. The other values come from outside `data`: the
  /// message id FCM assigned, and the title, body and image of the
  /// message's notification block, which win over the ones in `data`.
  ParsedPayload parse(
    Map<String, Object?> data, {
    String? fallbackId,
    String? title,
    String? body,
    String? imageUrl,
  }) {
    final warnings = <String>[];
    try {
      final payload = _parse(
        data,
        warnings,
        fallbackId: fallbackId,
        title: title,
        body: body,
        imageUrl: imageUrl,
      );
      return ParsedPayload._(payload, List.unmodifiable(warnings));
    } on Object catch (error) {
      warnings.add('unreadable payload: $error');
      return ParsedPayload._(null, List.unmodifiable(warnings));
    }
  }

  NotificationPayload? _parse(
    Map<String, Object?> data,
    List<String> warnings, {
    required String? fallbackId,
    required String? title,
    required String? body,
    required String? imageUrl,
  }) {
    final id = _text(data['id']) ?? _text(fallbackId);
    if (id == null) {
      warnings.add('missing id');
      return null;
    }
    final type = _text(data['type']);
    if (type == null) warnings.add('missing type, read as "unknown"');
    final extras = <String, String>{};
    for (final entry in data.entries) {
      if (schemaKeys.contains(entry.key)) continue;
      final value = _text(entry.value);
      if (value != null) extras[entry.key] = value;
    }
    return NotificationPayload(
      version: _version(data['v'], warnings),
      id: id,
      type: type ?? 'unknown',
      route: _text(data['route']),
      params: _params(data['params'], warnings),
      channelId: _text(data['channel']),
      priority: _priority(_text(data['priority']), warnings),
      privacy: _privacy(_text(data['privacy']), warnings),
      title: _text(title) ?? _text(data['title']),
      body: _text(body) ?? _text(data['body']),
      imageUrl: _image(_text(imageUrl) ?? _text(data['image']), warnings),
      group: _text(data['group']),
      collapseKey: _text(data['collapse']),
      expiresAt: _expiresAt(_text(data['expiresAt']), warnings),
      sender: _text(data['sender']),
      conversation: _text(data['conversation']),
      conversationTitle: _text(data['conversationTitle']),
      extras: Map.unmodifiable(extras),
    );
  }

  int _version(Object? raw, List<String> warnings) {
    final text = _text(raw);
    if (text == null) {
      warnings.add('missing v, read as 1');
      return 1;
    }
    final version = int.tryParse(text);
    if (version == null || version < 1) {
      warnings.add('invalid v "$text", read as 1');
      return 1;
    }
    if (version > supportedVersion) {
      warnings.add('v$version is newer than v$supportedVersion, best effort');
    }
    return version;
  }

  Map<String, String> _params(Object? raw, List<String> warnings) {
    if (raw == null) return const {};
    Object? decoded = raw;
    if (raw is String) {
      if (raw.trim().isEmpty) return const {};
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        warnings.add('params is not JSON, ignored');
        return const {};
      }
    }
    if (decoded is! Map) {
      warnings.add('params is not an object, ignored');
      return const {};
    }
    final params = <String, String>{};
    for (final entry in decoded.entries) {
      final value = _text(entry.value);
      if (value == null) {
        warnings.add('params.${entry.key} is not a plain value, ignored');
      } else {
        params['${entry.key}'] = value;
      }
    }
    return Map.unmodifiable(params);
  }

  NotificationPriority? _priority(String? text, List<String> warnings) {
    if (text == null) return null;
    final priority = switch (text.toLowerCase()) {
      'low' || 'min' => NotificationPriority.low,
      'default' || 'normal' => NotificationPriority.normal,
      'high' || 'max' => NotificationPriority.high,
      _ => null,
    };
    if (priority == null) warnings.add('unknown priority "$text", ignored');
    return priority;
  }

  PrivacyLevel? _privacy(String? text, List<String> warnings) {
    if (text == null) return null;
    final lower = text.toLowerCase();
    for (final level in PrivacyLevel.values) {
      if (level.name == lower) return level;
    }
    warnings.add('unknown privacy "$text", ignored');
    return null;
  }

  String? _image(String? text, List<String> warnings) {
    if (text == null) return null;
    if (text.startsWith('https://')) return text;
    warnings.add('image must be an https URL, ignored');
    return null;
  }

  DateTime? _expiresAt(String? text, List<String> warnings) {
    if (text == null) return null;
    final moment = DateTime.tryParse(text);
    if (moment == null) warnings.add('invalid expiresAt "$text", ignored');
    return moment?.toUtc();
  }

  /// A trimmed, non-empty string for plain values; null otherwise.
  static String? _text(Object? value) {
    final text = switch (value) {
      final String string => string.trim(),
      num() || bool() => '$value',
      _ => null,
    };
    return text == null || text.isEmpty ? null : text;
  }
}
