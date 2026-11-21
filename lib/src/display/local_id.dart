import 'dart:convert';

/// A notification id for [key] that is the same in every isolate and
/// every run (`String.hashCode` is not): FNV-1a over the UTF-8 bytes,
/// limited to 31 bits because Android ids are positive 32-bit ints.
int localNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(key)) {
    hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}
