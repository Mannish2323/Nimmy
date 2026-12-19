import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

class LocalChatException implements Exception {
  const LocalChatException(this.message);
  final String message;
}

/// Text in and text out. There is deliberately no tool or networking interface.
class LocalChat {
  static const _channel = MethodChannel('ai.nimmy.nimmy/local_chat');
  bool _active = false;
  int _generation = 0;

  Future<String> answer(
    String question, {
    String? previousQuestion,
    String? previousReply,
  }) async {
    if (utf8.encode(question).length > 768) {
      throw const LocalChatException('Please ask a shorter question.');
    }
    final generation = ++_generation;
    _active = true;
    try {
      final reply = await _channel
          .invokeMethod<String>('answer', {
            'question': question,
            if (previousQuestion != null && previousReply != null) ...{
              'previousQuestion': previousQuestion,
              'previousReply': previousReply,
            },
          })
          .timeout(const Duration(seconds: 90));
      if (generation != _generation) {
        throw const LocalChatException('Interaction stopped.');
      }
      if (reply == null || reply.trim().isEmpty) {
        throw const LocalChatException('No reply. Try a shorter question.');
      }
      return reply.trim();
    } on TimeoutException {
      if (generation == _generation) cancel();
      throw const LocalChatException(
        'On-device chat took too long. Try a shorter question.',
      );
    } on PlatformException catch (error) {
      if (error.code == 'cancelled' || error.code == 'locked') {
        throw const LocalChatException('Interaction stopped.');
      }
      throw const LocalChatException(
        'Could not run on-device chat. Check free space and close other apps.',
      );
    } on MissingPluginException {
      throw const LocalChatException(
        'On-device chat is unavailable in this build.',
      );
    } finally {
      if (generation == _generation) _active = false;
    }
  }

  void cancel() {
    if (!_active) return;
    _generation++;
    _active = false;
    unawaited(_stop());
  }

  Future<void> _stop() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on PlatformException {
      // The generation check still discards a late answer.
    } on MissingPluginException {
      // The engine may have already been detached.
    }
  }
}
