import 'dart:convert';

/// Wire contract shared with `services/voice-agent/app/protocol.py`.
///
/// Transport only: messages describe transcripts, speech, and channel state.
/// They never describe a tool call, authorization decision, or database write.
abstract final class VoiceProtocol {
  static const int version = 1;
  static const String topic = 'nimmy.voice';
  static const int maxPacketBytes = 16 * 1024;
  static const int maxSpeakChars = 1200;

  static String encode(Map<String, Object?> message) {
    return jsonEncode(<String, Object?>{'v': version, ...message});
  }

  /// Returns null for malformed, oversized, or unsupported packets.
  static Map<String, Object?>? decode(List<int> bytes) {
    if (bytes.length > maxPacketBytes) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      final message = <String, Object?>{
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value,
      };
      if (message['v'] != version) return null;
      final type = message['type'];
      if (type is! String || type.isEmpty) return null;
      return message;
    } on FormatException {
      return null;
    }
  }

  static String? stringField(Map<String, Object?> message, String key) {
    final value = message[key];
    return value is String ? value : null;
  }

  static bool? boolField(Map<String, Object?> message, String key) {
    final value = message[key];
    return value is bool ? value : null;
  }
}

/// Client -> agent message types.
abstract final class VoiceClientMessage {
  static const String captureStart = 'capture.start';
  static const String captureStop = 'capture.stop';
  static const String captureCancel = 'capture.cancel';
  static const String speak = 'speak';
  static const String speakStop = 'speak.stop';
  static const String ping = 'ping';
}

/// Agent -> client message types.
abstract final class VoiceServerMessage {
  static const String transcript = 'transcript';
  static const String speechStarted = 'speech.started';
  static const String speechDone = 'speech.done';
  static const String state = 'state';
  static const String error = 'error';
}
