import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Local-only bridge. Recognized phone commands never go to an AI provider.
class DeviceVoiceCommandResult {
  const DeviceVoiceCommandResult(this.status, this.message);
  final String status;
  final String message;
  bool get opened => status == 'opened';
}

class DeviceVoiceCommandRouter {
  static const _channel = MethodChannel('ai.nimmy.nimmy/bridge');
  static final _wake = RegExp(
    r'^(?:hey\s+)?nimmy(?:[,:]\s*|\s+|$)',
    caseSensitive: false,
  );
  static final _prefix = RegExp(
    r'^(?:dial|phone call|call karo|call|draft sms to|draft message to|send sms to|send message to|message to|text to|sms to|search web for|search the web for|google search|browse|internet par search karo|play game|launch game|open game|open package)(?:\s|$)',
    caseSensitive: false,
  );
  static const _exact = {
    'end call',
    'hang up',
    'disconnect call',
    'call kaat do',
    'call band karo',
    'screenshot',
    'take screenshot',
    'take a screenshot',
    'screenshot lo',
    'screen capture',
    'capture screen',
    'screen record',
    'record screen',
    'start screen recording',
    'stop screen recording',
    'screen recording',
    'screen recorder',
    'screen record karo',
    'analyze screen',
    'analyse screen',
    'screen analysis',
    'screen analyze karo',
  };
  static final _fact = RegExp(
    r"^(?:what time is it|what is the time|what.s the time|time now|current time|what is the date|what.s today.s date|date today|what day is it|battery|battery level|how much battery is left|कितने बजे हैं|अभी कितने बजे हैं|समय क्या है|अभी समय क्या है|आज क्या तारीख है|आज कौन सा दिन है|बैटरी कितनी है|बैटरी कितनी बची है)[?.।]?$",
    caseSensitive: false,
  );
  static bool matches(String raw) {
    final text = raw.trim().replaceFirst(_wake, '').trim().toLowerCase();
    return _fact.hasMatch(text) ||
        _exact.contains(text) ||
        _prefix.hasMatch(text) ||
        RegExp(r'^\+?[0-9][0-9 -]{1,29}\s+ko\s+call\s+karo$').hasMatch(text);
  }

  static Future<DeviceVoiceCommandResult?> dispatch(String raw) async {
    if (!matches(raw)) return null;
    const unavailable = DeviceVoiceCommandResult(
      'unavailable',
      'This phone control is unavailable. No action was verified.',
    );
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return unavailable;
    }
    try {
      final reply = await _channel
          .invokeMapMethod<String, String>('deviceVoiceCommand', {
            'text': raw,
            if (_fact.hasMatch(raw.trim().replaceFirst(_wake, '').trim()))
              'factOnly': true,
          });
      if (reply == null ||
          !const {
            'answered',
            'opened',
            'needs_input',
            'unsupported',
            'blocked',
            'unavailable',
          }.contains(reply['status'])) {
        return unavailable;
      }
      final message = reply['message'];
      if (message == null || message.isEmpty) return unavailable;
      return DeviceVoiceCommandResult(reply['status']!, message);
    } catch (_) {
      // Do not retry automatically or send text to a cloud model after native failure.
      return unavailable;
    }
  }
}
