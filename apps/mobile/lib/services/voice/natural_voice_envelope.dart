import 'dart:math' as math;
import 'dart:typed_data';

/// Reads actual PCM samples near Android's reported playback position.
/// Unsupported WAV encodings intentionally produce no visual audio level.
class NaturalVoiceEnvelope {
  NaturalVoiceEnvelope._(
    this._data,
    this._offset,
    this._length,
    this._rate,
    this._channels,
  );

  final ByteData _data;
  final int _offset, _length, _rate, _channels;

  static NaturalVoiceEnvelope? parse(Uint8List bytes) {
    if (bytes.length < 44 || bytes.length > 6000000) return null;
    final data = ByteData.sublistView(bytes);
    bool tag(int offset, String value) {
      if (offset + value.length > bytes.length) return false;
      for (var i = 0; i < value.length; i++) {
        if (bytes[offset + i] != value.codeUnitAt(i)) return false;
      }
      return true;
    }

    if (!tag(0, 'RIFF') || !tag(8, 'WAVE')) return null;
    final end = data.getUint32(4, Endian.little) + 8;
    if (end > bytes.length || end < 44) return null;
    int? rate, channels, offset, length;
    for (var at = 12; at + 8 <= end;) {
      final size = data.getUint32(at + 4, Endian.little);
      final start = at + 8;
      if (size > end - start) return null;
      if (tag(at, 'fmt ')) {
        if (size < 16 ||
            data.getUint16(start, Endian.little) != 1 ||
            data.getUint16(start + 14, Endian.little) != 16) {
          return null;
        }
        channels = data.getUint16(start + 2, Endian.little);
        rate = data.getUint32(start + 4, Endian.little);
        if (channels < 1 || channels > 2 || rate < 8000 || rate > 96000 ||
            data.getUint16(start + 12, Endian.little) != channels * 2) {
          return null;
        }
      } else if (tag(at, 'data')) {
        offset = start;
        length = size;
      }
      at = start + size + (size.isOdd ? 1 : 0);
    }
    if (rate == null || channels == null || offset == null ||
        length == null || length < channels * 2) {
      return null;
    }
    return NaturalVoiceEnvelope._(data, offset, length, rate, channels);
  }

  double levelAt(int milliseconds) {
    if (milliseconds < 0) return 0;
    final frameSize = _channels * 2;
    final frames = _length ~/ frameSize;
    final first = milliseconds * _rate ~/ 1000;
    if (first >= frames) return 0;
    final count = math.min(_rate ~/ 30, frames - first);
    var sum = 0.0;
    for (var i = 0; i < count * _channels; i++) {
      final index = _offset + first * frameSize + i * 2;
      final sample = _data.getInt16(index, Endian.little) / 32768.0;
      sum += sample * sample;
    }
    return (math.sqrt(sum / (count * _channels)) * 3.5)
        .clamp(0.0, 1.0).toDouble();
  }
}
