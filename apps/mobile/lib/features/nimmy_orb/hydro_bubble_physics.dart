import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Viewport constraints for clamping and snapping the floating Hydro AI Bubble.
class HydroViewportBounds {
  const HydroViewportBounds({
    required this.size,
    this.margin = 16,
    this.topInset = 16,
    this.bottomInset = 104,
  });

  final Size size;
  final double margin;
  final double topInset;
  final double bottomInset;
}

/// Proximity and capture-zone state between the dragged bubble and bottom bin.
class HydroBinProximity {
  const HydroBinProximity({
    required this.distance,
    required this.proximity,
    required this.inCaptureZone,
    required this.binScale,
  });

  final double distance;
  final double proximity;
  final bool inCaptureZone;
  final double binScale;
}

/// Individual droplet or beam particle emitted when the bubble dissolves in the bin.
class HydroShatterParticle {
  const HydroShatterParticle({
    required this.position,
    required this.velocity,
    required this.radius,
    required this.alpha,
    required this.decay,
    required this.color,
    required this.isBeam,
  });

  final Offset position;
  final Offset velocity;
  final double radius;
  final double alpha;
  final double decay;
  final Color color;
  final bool isBeam;

  HydroShatterParticle copyWith({
    Offset? position,
    Offset? velocity,
    double? alpha,
  }) {
    return HydroShatterParticle(
      position: position ?? this.position,
      velocity: velocity ?? this.velocity,
      radius: radius,
      alpha: alpha ?? this.alpha,
      decay: decay,
      color: color,
      isBeam: isBeam,
    );
  }
}

/// Clamp floating bubble top-left offset safely within visible bounds.
Offset clampHydroBubblePosition(
  Offset position,
  double bubbleSize,
  HydroViewportBounds bounds,
) {
  final maxX = math.max(
    bounds.margin,
    bounds.size.width - bubbleSize - bounds.margin,
  );
  final maxY = math.max(
    bounds.topInset,
    bounds.size.height - bubbleSize - bounds.bottomInset,
  );

  return Offset(
    position.dx.clamp(bounds.margin, maxX).toDouble(),
    position.dy.clamp(bounds.topInset, maxY).toDouble(),
  );
}

/// Snap bubble horizontally to whichever edge is closer on drag release.
Offset snapHydroBubbleToEdge(
  Offset position,
  double bubbleSize,
  HydroViewportBounds bounds,
) {
  final clamped = clampHydroBubblePosition(position, bubbleSize, bounds);
  final centerX = clamped.dx + bubbleSize / 2;
  final snapLeft = centerX < bounds.size.width / 2;
  final targetX = snapLeft
      ? bounds.margin
      : math.max(bounds.margin, bounds.size.width - bubbleSize - bounds.margin);

  return Offset(targetX, clamped.dy);
}

/// Screen-space center for the bottom drag-to-bin dismiss target.
Offset computeHydroBinCenter(
  HydroViewportBounds bounds, {
  double binSize = 68,
  double extraBottomOffset = 20,
}) {
  return Offset(
    bounds.size.width / 2,
    bounds.size.height - bounds.bottomInset - extraBottomOffset - binSize / 2,
  );
}

/// Evaluate distance and magnetic scale for the drag-to-bin target.
HydroBinProximity computeHydroBinProximity({
  required Offset bubbleTopLeft,
  required double bubbleSize,
  required Offset binCenter,
  double captureRadius = 76,
}) {
  final bubbleCenter = Offset(
    bubbleTopLeft.dx + bubbleSize / 2,
    bubbleTopLeft.dy + bubbleSize / 2,
  );
  final distance = (bubbleCenter - binCenter).distance;
  final influenceRadius = captureRadius * 2.1;
  final rawProximity = (1.0 - (distance / influenceRadius)).clamp(0.0, 1.0);
  final inCaptureZone = distance <= captureRadius;
  final binScale = inCaptureZone ? 1.24 : 1.0 + rawProximity * 0.14;

  return HydroBinProximity(
    distance: distance,
    proximity: rawProximity,
    inCaptureZone: inCaptureZone,
    binScale: binScale,
  );
}

/// Spawn hydro droplets and radiant beam particles when dismissed into the bin.
List<HydroShatterParticle> spawnHydroShatterParticles({
  required Offset origin,
  required Color primaryColor,
  required Color accentColor,
  int count = 38,
  int? seed,
  bool includeBeams = true,
}) {
  final rng = seed != null ? math.Random(seed) : math.Random();
  final particles = <HydroShatterParticle>[];

  for (var i = 0; i < count; i++) {
    final angle = (i / count) * math.pi * 2 + (rng.nextDouble() - 0.5) * 0.35;
    final isBeam = includeBeams && i % 3 == 0;
    final speed = isBeam
        ? 190.0 + rng.nextDouble() * 210.0
        : 100.0 + rng.nextDouble() * 170.0;

    particles.add(
      HydroShatterParticle(
        position:
            origin +
            Offset(
              (rng.nextDouble() - 0.5) * 14,
              (rng.nextDouble() - 0.5) * 14,
            ),
        velocity: Offset(
          math.cos(angle) * speed,
          math.sin(angle) * speed - 40.0,
        ),
        radius: isBeam
            ? 2.2 + rng.nextDouble() * 2.0
            : 3.0 + rng.nextDouble() * 4.2,
        alpha: 1.0,
        decay: isBeam
            ? 1.5 + rng.nextDouble() * 0.5
            : 1.2 + rng.nextDouble() * 0.4,
        color: i.isEven ? primaryColor : accentColor,
        isBeam: isBeam,
      ),
    );
  }

  return particles;
}

/// Step shatter particle simulation forward with fluid drag and gravity.
List<HydroShatterParticle> stepHydroShatterParticles(
  List<HydroShatterParticle> particles,
  double dtSeconds,
) {
  final dt = dtSeconds.clamp(0.0, 0.05);
  final drag = math.pow(0.24, dt).toDouble();
  const gravity = 340.0;
  final next = <HydroShatterParticle>[];

  for (final p in particles) {
    final alpha = p.alpha - p.decay * dt;
    if (alpha <= 0.02) continue;

    final vx = p.velocity.dx * drag;
    final vy = p.velocity.dy * drag + gravity * dt;
    final pos = p.position + Offset(vx * dt, vy * dt);

    next.add(p.copyWith(position: pos, velocity: Offset(vx, vy), alpha: alpha));
  }

  return next;
}
