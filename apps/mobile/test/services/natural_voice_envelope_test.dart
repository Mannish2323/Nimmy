import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/voice/natural_voice_envelope.dart';

Uint8List fixture() {
  const rate = 8000;
  final data = ByteData(44 + rate * 2);
  void tag(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      data.setUint8(offset + i, text.codeUnitAt(i));
    }
  }
  tag(0, 'RIFF');
  data.setUint32(4, data.lengthInBytes - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, rate * 2, Endian.little);
  for (var i = rate ~/ 2; i < rate; i++) {
    data.setInt16(44 + 2 * i, i.isEven ? 16000 : -16000, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('silent and voiced PCM follow the actual playback position', () {
    final envelope = NaturalVoiceEnvelope.parse(fixture())!;
    expect(envelope.levelAt(100), 0);
    expect(envelope.levelAt(700), greaterThan(.8));
    expect(envelope.levelAt(-1), 0);
    expect(envelope.levelAt(1000), 0);
  });

  test('truncated, non-PCM or invalid WAV returns no audio level', () {
    final data = fixture();
    expect(NaturalVoiceEnvelope.parse(data.sublist(0, 50)), isNull);
    ByteData.sublistView(data).setUint16(20, 3, Endian.little);
    expect(NaturalVoiceEnvelope.parse(data), isNull);
    expect(NaturalVoiceEnvelope.parse(Uint8List(100)), isNull);
  });
}
