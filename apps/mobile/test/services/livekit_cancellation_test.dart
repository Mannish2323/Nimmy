import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/livekit_voice_service.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/voice_token_client.dart';

class _DelayedTokens implements VoiceTokenSource {
  final requested = Completer<void>();
  final response = Completer<VoiceCredentials>();
  int closes = 0;
  @override
  Future<VoiceCredentials> fetch() {
    if (!requested.isCompleted) requested.complete();
    return response.future;
  }

  @override
  void close() {
    closes++;
  }

  void resolve() => response.complete(
    const VoiceCredentials(
      url: 'wss://test.invalid',
      token: 'test',
      room: 'test',
      identity: 'owner',
      agentName: 'nimmy',
    ),
  );
}

void main() {
  test(
    'cancel during token setup prevents late microphone connection',
    () async {
      final tokens = _DelayedTokens();
      var rooms = 0;
      final voice = LiveKitVoiceService(
        tokenSource: tokens,
        roomFactory: () {
          rooms++;
          throw StateError('Must not open');
        },
      );
      final errors = <VoiceCaptureError>[];
      final statuses = <String>[];
      final starting = voice.startCommandCapture(
        onTranscript: (_, _) {},
        onError: errors.add,
        onStatus: statuses.add,
      );
      await tokens.requested.future;
      await voice.cancelListening();
      tokens.resolve();
      expect((await starting).started, isFalse);
      expect(rooms, 0);
      expect(errors, isEmpty);
      expect(statuses, isEmpty);
      expect(voice.isListening, isFalse);
      await voice.shutdown();
    },
  );
  test('stop during token setup prevents late private speech', () async {
    final tokens = _DelayedTokens();
    var rooms = 0;
    final voice = LiveKitVoiceService(
      tokenSource: tokens,
      roomFactory: () {
        rooms++;
        throw StateError('Must not open');
      },
    );
    final speaking = voice.speak('Private response');
    await tokens.requested.future;
    expect(await voice.stopSpeaking(), isTrue);
    tokens.resolve();
    expect(await speaking, isFalse);
    expect(rooms, 0);
    await voice.shutdown();
  });
  test('shutdown revokes both pending operations and cannot reopen', () async {
    final tokens = _DelayedTokens();
    var rooms = 0;
    final voice = LiveKitVoiceService(
      tokenSource: tokens,
      roomFactory: () {
        rooms++;
        throw StateError('Must not open');
      },
    );
    final starting = voice.startCommandCapture(
      onTranscript: (_, _) {},
      onError: (_) {},
      onStatus: (_) {},
    );
    final speaking = voice.speak('Private response');
    await tokens.requested.future;
    await voice.shutdown();
    tokens.resolve();
    expect((await starting).started, isFalse);
    expect(await speaking, isFalse);
    expect(await voice.speak('Late response'), isFalse);
    expect(rooms, 0);
    expect(tokens.closes, 1);
  });
}
