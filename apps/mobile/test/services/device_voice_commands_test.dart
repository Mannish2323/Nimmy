import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/device_voice_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ai.nimmy.nimmy/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });
  test('matches explicit commands, preserves current task and app routing', () {
    for (final s in [
      'Hey Nimmy, call 123',
      'what is the time',
      'अभी कितने बजे हैं',
      'बैटरी कितनी है',
      'draft sms to 123: hello',
      'browse cats',
      'play game com.test.game',
      'screenshot',
      '9876543210 ko call karo',
    ]) {
      expect(DeviceVoiceCommandRouter.matches(s), isTrue, reason: s);
    }
    for (final s in [
      'remember this: call 123',
      'remember this: battery level',
      'create task call 123',
      'open app WhatsApp',
      'text formatting',
      'what is a screenshot',
      'create task 123456 ko call karo',
    ]) {
      expect(DeviceVoiceCommandRouter.matches(s), isFalse, reason: s);
    }
  });
  test('dispatches once, preserves exact draft and result', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      expect(call.method, 'deviceVoiceCommand');
      expect(call.arguments, {'text': 'draft sms to 123: Hello!'});
      return {'status': 'opened', 'message': 'Draft opened. Not sent.'};
    });
    final result = await DeviceVoiceCommandRouter.dispatch(
      'draft sms to 123: Hello!',
    );
    expect(result!.opened, isTrue);
    expect(calls, 1);
  });
  test('missing and malformed native responses fail closed', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(
      (await DeviceVoiceCommandRouter.dispatch('dial 123'))!.status,
      'unavailable',
    );
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'status': 'sent', 'message': 'Sent'},
    );
    expect(
      (await DeviceVoiceCommandRouter.dispatch('dial 123'))!.status,
      'unavailable',
    );
    messenger.setMockMethodCallHandler(
      channel,
      (_) async =>
          throw PlatformException(code: 'error', message: 'private data'),
    );
    final outcome = await DeviceVoiceCommandRouter.dispatch('dial 123');
    expect(outcome!.status, 'unavailable');
    expect(outcome.message, isNot(contains('private data')));
  });
  test('non Android and ordinary commands never dispatch', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => fail('Unexpected native call'),
    );
    expect(
      (await DeviceVoiceCommandRouter.dispatch('dial 123'))!.status,
      'unavailable',
    );
    expect(await DeviceVoiceCommandRouter.dispatch('create task test'), isNull);
  });
}
