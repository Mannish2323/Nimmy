/// Relative per-capture activity, not a calibrated sound-pressure measurement.
class SpeechLevelNormalizer {
  double? _minimum;
  double? _maximum;
  void reset() {
    _minimum = null;
    _maximum = null;
  }

  double? add(double value) {
    if (!value.isFinite) return null;
    _minimum = _minimum == null || value < _minimum! ? value : _minimum;
    _maximum = _maximum == null || value > _maximum! ? value : _maximum;
    final range = _maximum! - _minimum!;
    return range < 1 ? 0 : ((value - _minimum!) / range).clamp(0.0, 1.0);
  }
}
