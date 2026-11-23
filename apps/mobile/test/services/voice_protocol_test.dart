import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/voice_protocol.dart';

void main() {
  group('VoiceProtocol', () {
    test('encode stamps the version and decode round-trips', () {
      final encoded = VoiceProtocol.encode({
        'type': VoiceClientMessage.captureStart,
        'request_id': 'req-1',
      });
      final decoded = VoiceProtocol.decode(encoded.codeUnits);

      expect(decoded, isNotNull);
      expect(decoded!['v'], VoiceProtocol.version);
      expect(
        VoiceProtocol.stringField(decoded, 'type'),
        VoiceClientMessage.captureStart,
      );
      expect(VoiceProtocol.stringField(decoded, 'request_id'), 'req-1');
    });

    test('rejects unsupported versions and types', () {
      expect(
        VoiceProtocol.decode('{"v":2,"type":"capture.start"}'.codeUnits),
        isNull,
      );
      expect(
        VoiceProtocol.decode('{"v":1,"type":""}'.codeUnits),
        isNull,
      );
    });

    test('rejects malformed, non-object, and oversized packets', () {
      expect(VoiceProtocol.decode('not-json'.codeUnits), isNull);
      expect(VoiceProtocol.decode('[1,2,3]'.codeUnits), isNull);
      expect(VoiceProtocol.decode([0xff, 0xfe]), isNull);
      expect(
        VoiceProtocol.decode(List<int>.filled(VoiceProtocol.maxPacketBytes + 1, 32)),
        isNull,
      );
    });

    test('exposes typed field helpers', () {
      final message = <String, Object?>{
        'text': 'hello',
        'final': true,
        'value': 3,
      };
      expect(VoiceProtocol.stringField(message, 'text'), 'hello');
      expect(VoiceProtocol.boolField(message, 'final'), isTrue);
      expect(VoiceProtocol.stringField(message, 'value'), isNull);
      expect(VoiceProtocol.boolField(message, 'missing'), isNull);
    });
  });
}
