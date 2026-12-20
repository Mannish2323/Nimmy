import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/voice_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const command = MethodChannel('ai.nimmy.nimmy/offline_command');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late VoiceService voice;
  setUp(() {
    calls.clear();
    voice = VoiceService();
    configureDeviceSpeech(voice, language: 'hindi', volume: 1, usePack: true);
    messenger.setMockMethodCallHandler(command, (call) async {
      calls.add(call);
      return true;
    });
  });
  tearDown(() async {
    await voice.shutdown();
    messenger.setMockMethodCallHandler(command, null);
  });
  test(
    'foreground voice binds actual meter and final result to its own capture',
    () async {
      final words = <String>[];
      final levels = <double>[];
      final start = await voice.startCommandCapture(
        onTranscript: (t, finalText) {
          if (finalText) words.add(t);
        },
        onError: (e) => fail(e.message),
        onStatus: (_) {},
        onSoundLevel: levels.add,
        onDevice: true,
      );
      expect(start.started, isTrue);
      expect(calls.single.method, 'listen');
      final id = calls.single.arguments['id'] as int;
      Future<void> emit(String method, Map<String, Object> args) async {
        await messenger.handlePlatformMessage(
          command.name,
          command.codec.encodeMethodCall(MethodCall(method, args)),
          (_) {},
        );
      }

      await emit('level', {'id': id, 'rms': 434.0});
      await emit('final', {'id': id - 1, 'text': 'stale'});
      await emit('final', {'id': id, 'text': 'कितने बजे हैं'});
      expect(words, ['कितने बजे हैं']);
      expect(levels, [434.0]);
      await voice.stopListening();
      expect(calls.last.method, 'cancel');
      expect(voice.isListening, isFalse);
    },
  );
  test(
    'revoked native start does not fall through to a network recognizer',
    () async {
      messenger.setMockMethodCallHandler(command, (_) async => false);
      final result = await voice.startCommandCapture(
        onTranscript: (_, _) => fail('unexpected text'),
        onError: (_) {},
        onStatus: (_) {},
        onDevice: true,
      );
      expect(result.started, isFalse);
      expect(voice.isListening, isFalse);
    },
  );
}
