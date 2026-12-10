import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Bounded visual spring. This is not a physical fluid solver.
class HydroDropletMotion extends ChangeNotifier {
  double phase = 0;
  double reactionAge = 10;
  Offset displacement = Offset.zero;
  Offset velocity = Offset.zero;
  Offset target = Offset.zero;
  double energy = 0;
  double _energyTarget = 0;
  bool measured = false;

  void setAudioLevel(double? value, {bool settle = false}) {
    measured = value != null && value.isFinite;
    _energyTarget = measured ? value!.clamp(0.0, 1.0) : 0;
    if (settle) energy = _energyTarget;
    notifyListeners();
  }

  void touch(Offset value, {bool immediately = false}) {
    target = value.distance > 1 ? value / value.distance : value;
    if (immediately) {
      displacement = target;
      velocity = Offset.zero;
    }
    notifyListeners();
  }

  void release({bool immediately = false}) =>
      touch(Offset.zero, immediately: immediately);

  void react() {
    reactionAge = 0;
    notifyListeners();
  }

  void settle() {
    displacement = target;
    velocity = Offset.zero;
    energy = _energyTarget;
    notifyListeners();
  }

  void advance(double delta, {double speed = 1}) {
    if (!delta.isFinite || delta <= 0) return;
    final dt = delta.clamp(0.0, 1 / 30);
    phase = (phase + dt * speed.clamp(0.5, 1.8)) % (math.pi * 200);
    reactionAge += dt;
    final acceleration = (target - displacement) * 145 - velocity * 21;
    velocity += acceleration * dt;
    displacement += velocity * dt;
    energy += (_energyTarget - energy) * (1 - math.exp(-dt * 12));
    notifyListeners();
  }
}
