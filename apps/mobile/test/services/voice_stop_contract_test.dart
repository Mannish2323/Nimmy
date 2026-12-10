import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/livekit_voice_service.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/voice_token_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ai.nimmy.nimmy/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'device stop returns the native success result through VoiceGateway',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return true;
      });
      final VoiceGateway voice = VoiceService();

      expect(await voice.stopSpeaking(), isTrue);
      expect(calls, ['stopSpeaking']);
    },
  );

  test('device stop reports platform failure instead of success', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'TTS_UNAVAILABLE');
    });
    final VoiceGateway voice = VoiceService();

    expect(await voice.stopSpeaking(), isFalse);
  });

  test('idle cloud stop is boolean, idempotent and does not connect', () async {
    final tokens = _UnusedTokenSource();
    final VoiceGateway voice = LiveKitVoiceService(
      tokenSource: tokens,
      roomFactory: () =>
          throw StateError('Stopping idle speech must not connect'),
    );

    expect(await voice.stopSpeaking(), isTrue);
    expect(await voice.stopSpeaking(), isTrue);
    expect(tokens.fetchCalls, 0);
    await voice.shutdown();
    await voice.shutdown();
    expect(tokens.closeCalls, 1);
  });

  test('cloud stop after shutdown does not reopen the transport', () async {
    final tokens = _UnusedTokenSource();
    final VoiceGateway voice = LiveKitVoiceService(
      tokenSource: tokens,
      roomFactory: () => throw StateError('Stopped transport must stay closed'),
    );
    await voice.shutdown();

    expect(await voice.stopSpeaking(), isTrue);
    expect(tokens.fetchCalls, 0);
    expect(tokens.closeCalls, 1);
  });
}

class _UnusedTokenSource implements VoiceTokenSource {
  int fetchCalls = 0;
  int closeCalls = 0;

  @override
  Future<VoiceCredentials> fetch() async {
    fetchCalls += 1;
    throw StateError('No cloud credentials should be requested');
  }

  @override
  void close() {
    closeCalls += 1;
  }
}
