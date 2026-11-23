import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/nimmy_state.dart';

export '../../models/nimmy_state.dart';

/// 🟣 Nimmy AI Intelligent Reactive Particle Orb
/// Features:
/// - Dynamic ChatGPT-style swirling luminous particle cloud
/// - Expressive animated glowing eyes with natural blinking & state morphing
/// - Responsive to voice / audio amplitude waves
/// - Interactive finger touch tracking & particle dispersion
class NimmyOrbWidget extends StatefulWidget {
  const NimmyOrbWidget({
    super.key,
    this.size = 180,
    this.state = NimmyOrbState.idle,
    this.onTap,
    this.audioLevel = 0.35,
  });

  final double size;
  final NimmyOrbState state;
  final VoidCallback? onTap;
  final double audioLevel;

  @override
  State<NimmyOrbWidget> createState() => _NimmyOrbWidgetState();
}

class _NimmyOrbWidgetState extends State<NimmyOrbWidget>
    with TickerProviderStateMixin {
  late final AnimationController _breath;
  late final AnimationController _orbit;
  late final AnimationController _blink;

  Offset _touchTarget = Offset.zero;
  Offset _smoothTouch = Offset.zero;
  bool _isTouching = false;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _orbit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6500),
    )..repeat();

    // Natural eye blink every 3.8 seconds
    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );

    _scheduleNextBlink();
  }

  void _scheduleNextBlink() {
    Future.delayed(Duration(milliseconds: 2800 + math.Random().nextInt(2200)), () {
      if (!mounted) return;
      _blink.forward().then((_) {
        if (!mounted) return;
        _blink.reverse().then((_) => _scheduleNextBlink());
      });
    });
  }

  @override
  void dispose() {
    _breath.dispose();
    _orbit.dispose();
    _blink.dispose();
    super.dispose();
  }

  void _handleTouch(Offset localPos) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final delta = localPos - center;
    final maxDist = widget.size * 0.45;
    final clamped = Offset(
      (delta.dx / maxDist).clamp(-1.0, 1.0),
      (delta.dy / maxDist).clamp(-1.0, 1.0),
    );
    setState(() {
      _isTouching = true;
      _touchTarget = clamped;
    });
  }

  void _endTouch() {
    setState(() {
      _isTouching = false;
      _touchTarget = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final stateLabel = widget.state.name;

    // Smooth lerp toward touch target
    _smoothTouch = Offset.lerp(_smoothTouch, _touchTarget, 0.18) ?? Offset.zero;

    return Semantics(
      button: widget.onTap != null,
      label: 'Nimmy Orb is $stateLabel',
      child: GestureDetector(
        onTap: widget.onTap,
        onPanDown: (d) => _handleTouch(d.localPosition),
        onPanUpdate: (d) => _handleTouch(d.localPosition),
        onPanEnd: (_) => _endTouch(),
        onPanCancel: () => _endTouch(),
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: Listenable.merge([_breath, _orbit, _blink]),
            builder: (context, _) {
              final breath = reducedMotion ? 0.5 : _breath.value;
              final orbit = reducedMotion ? 0.15 : _orbit.value;
              final blink = _blink.value;

              return SizedBox.square(
                dimension: widget.size,
                child: CustomPaint(
                  painter: _NimmyParticleOrbPainter(
                    state: widget.state,
                    breath: breath,
                    phase: orbit,
                    blink: blink,
                    audioLevel: widget.audioLevel.clamp(0.0, 1.0),
                    touchOffset: _smoothTouch,
                    isTouching: _isTouching,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NimmyParticleOrbPainter extends CustomPainter {
  const _NimmyParticleOrbPainter({
    required this.state,
    required this.breath,
    required this.phase,
    required this.blink,
    required this.audioLevel,
    required this.touchOffset,
    required this.isTouching,
  });

  final NimmyOrbState state;
  final double breath;
  final double phase;
  final double blink;
  final double audioLevel;
  final Offset touchOffset;
  final bool isTouching;

  Color get primaryColor => switch (state) {
    NimmyOrbState.wakeDetected => const Color(0xFF06B6D4), // Cyan
    NimmyOrbState.listening => const Color(0xFF38BDF8),    // Sky
    NimmyOrbState.transcribing ||
    NimmyOrbState.understanding ||
    NimmyOrbState.thinking => const Color(0xFF6366F1),      // Indigo
    NimmyOrbState.confirming => const Color(0xFFF59E0B),    // Amber
    NimmyOrbState.executing => const Color(0xFFA855F7),     // Purple
    NimmyOrbState.success => const Color(0xFF10B981),       // Emerald
    NimmyOrbState.speaking => const Color(0xFFC084FC),      // Lavender
    NimmyOrbState.error => const Color(0xFFEC4899),         // Pink/Red
    NimmyOrbState.recording => const Color(0xFFEF4444),     // Red
    NimmyOrbState.cancelled ||
    NimmyOrbState.offline => const Color(0xFF94A3B8),      // Slate
    NimmyOrbState.idle => const Color(0xFF8B5CF6),          // Deep Purple
  };

  Color get accentColor => switch (state) {
    NimmyOrbState.listening => const Color(0xFF00F5FF),
    NimmyOrbState.speaking => const Color(0xFFE879F9),
    NimmyOrbState.success => const Color(0xFF34D399),
    NimmyOrbState.thinking => const Color(0xFFFBBF24),
    _ => const Color(0xFF38BDF8),
  };

  double get speedMultiplier => switch (state) {
    NimmyOrbState.thinking => 2.4,
    NimmyOrbState.listening || NimmyOrbState.speaking => 1.8,
    NimmyOrbState.wakeDetected => 2.2,
    _ => 1.0,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide / 2) * 0.72;
    final responsiveAudio = (state == NimmyOrbState.listening || state == NimmyOrbState.speaking)
        ? audioLevel
        : (state == NimmyOrbState.thinking ? 0.45 : 0.2);

    // 1. Layered Ambient Chromatic Glow
    _drawAtmosphere(canvas, center, radius, responsiveAudio);

    // 2. ChatGPT-Style Swirling Quantum Particle Cloud
    _drawParticleCloud(canvas, center, radius, responsiveAudio);

    // 3. Central Luminous Sphere Core
    _drawLuminousCore(canvas, center, radius, responsiveAudio);

    // 4. Two Expressive Animated Eyes
    _drawExpressiveEyes(canvas, center, radius);

    // 5. Audio Wave Energy Ribbons (Active in listening / speaking)
    if (state == NimmyOrbState.listening || state == NimmyOrbState.speaking) {
      _drawVoiceWavelets(canvas, center, radius, responsiveAudio);
    }
  }

  void _drawAtmosphere(Canvas canvas, Offset center, double radius, double audio) {
    final glowRadius = radius * (1.35 + breath * 0.08 + audio * 0.22);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primaryColor.withValues(alpha: 0.28 + audio * 0.15),
          accentColor.withValues(alpha: 0.12),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));

    canvas.drawCircle(center, glowRadius, glowPaint);
  }

  void _drawParticleCloud(Canvas canvas, Offset center, double radius, double audio) {
    final rng = math.Random(1994);
    const particleCount = 110;

    for (var i = 0; i < particleCount; i++) {
      final baseAngle = rng.nextDouble() * math.pi * 2;
      final distanceRatio = 0.5 + rng.nextDouble() * 0.75;
      final orbitSpeed = (0.6 + rng.nextDouble() * 0.8) * speedMultiplier;
      final direction = i % 3 == 0 ? -1.0 : 1.0;
      final angle = baseAngle + phase * math.pi * 2 * orbitSpeed * direction;

      // Particle position
      var dist = radius * distanceRatio * (1.0 + breath * 0.04 + audio * 0.16);
      var px = center.dx + math.cos(angle) * dist;
      var py = center.dy + math.sin(angle) * dist * (0.8 + 0.2 * math.cos(angle * 2));

      // Finger touch repulsion
      if (isTouching) {
        final touchPos = center + touchOffset * radius;
        final toTouch = Offset(px, py) - touchPos;
        final d = toTouch.distance;
        if (d < radius * 0.8 && d > 0.01) {
          final push = (1.0 - (d / (radius * 0.8))) * 24.0;
          px += (toTouch.dx / d) * push;
          py += (toTouch.dy / d) * push;
        }
      }

      // Particle size and luminous opacity
      final depthFactor = (math.sin(angle + i) + 1.0) / 2.0;
      final pRadius = (1.1 + rng.nextDouble() * 2.2) * (0.8 + depthFactor * 0.5);
      final pColor = Color.lerp(
        primaryColor.withValues(alpha: 0.35 + depthFactor * 0.5),
        accentColor.withValues(alpha: 0.85),
        rng.nextDouble() * 0.6,
      )!;

      final pPaint = Paint()
        ..color = pColor
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(px, py), pRadius, pPaint);
    }
  }

  void _drawLuminousCore(Canvas canvas, Offset center, double radius, double audio) {
    final coreRadius = radius * (0.62 + breath * 0.03 + audio * 0.08);
    final coreRect = Rect.fromCircle(center: center, radius: coreRadius);

    // Deep luminous obsidian glass gradient
    final corePaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(-0.25 + touchOffset.dx * 0.3, -0.3 + touchOffset.dy * 0.3),
        radius: 0.95,
        colors: [
          Color.lerp(Colors.white, accentColor, 0.3)!.withValues(alpha: 0.85),
          primaryColor.withValues(alpha: 0.92),
          const Color(0xFF1E1035).withValues(alpha: 0.95),
          const Color(0xFF090614),
        ],
        stops: const [0.0, 0.25, 0.68, 1.0],
      ).createShader(coreRect);

    canvas.drawCircle(center, coreRadius, corePaint);

    // Iridescent energy rim ring
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = SweepGradient(
        colors: [
          primaryColor.withValues(alpha: 0.1),
          accentColor.withValues(alpha: 0.95),
          Colors.white.withValues(alpha: 0.7),
          primaryColor.withValues(alpha: 0.1),
        ],
        transform: GradientRotation(phase * math.pi * 2 * speedMultiplier),
      ).createShader(coreRect);

    canvas.drawCircle(center, coreRadius * 1.01, rimPaint);
  }

  void _drawExpressiveEyes(Canvas canvas, Offset center, double radius) {
    final eyeSpacing = radius * 0.32;
    final eyeBaseWidth = radius * 0.15;
    final eyeBaseHeight = radius * 0.24;

    // Blink squashes height down to a horizontal slit
    final eyeHeight = (1.0 - blink) * eyeBaseHeight;
    final isBlinking = blink > 0.85;

    // Pupil parallax tracking finger touch or state
    final pupilOffset = Offset(
      touchOffset.dx * (eyeBaseWidth * 0.4),
      touchOffset.dy * (eyeBaseHeight * 0.35),
    );

    final leftCenter = center + Offset(-eyeSpacing + pupilOffset.dx, -radius * 0.04 + pupilOffset.dy);
    final rightCenter = center + Offset(eyeSpacing + pupilOffset.dx, -radius * 0.04 + pupilOffset.dy);

    final eyeGlowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    final eyePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    if (isBlinking) {
      // Slit during full blink
      final slitPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(leftCenter - Offset(eyeBaseWidth * 0.6, 0), leftCenter + Offset(eyeBaseWidth * 0.6, 0), slitPaint);
      canvas.drawLine(rightCenter - Offset(eyeBaseWidth * 0.6, 0), rightCenter + Offset(eyeBaseWidth * 0.6, 0), slitPaint);
      return;
    }

    if (state == NimmyOrbState.success) {
      // Happy curved arches ^ ^
      final archPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;

      final leftRect = Rect.fromCenter(center: leftCenter, width: eyeBaseWidth * 1.2, height: eyeBaseHeight * 0.8);
      final rightRect = Rect.fromCenter(center: rightCenter, width: eyeBaseWidth * 1.2, height: eyeBaseHeight * 0.8);

      canvas.drawArc(leftRect, math.pi * 1.1, math.pi * 0.8, false, archPaint);
      canvas.drawArc(rightRect, math.pi * 1.1, math.pi * 0.8, false, archPaint);
      return;
    }

    // Modern Pill/Oval Eyes with Soft Glow
    final leftRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: leftCenter, width: eyeBaseWidth, height: eyeHeight),
      Radius.circular(eyeBaseWidth / 2),
    );
    final rightRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: rightCenter, width: eyeBaseWidth, height: eyeHeight),
      Radius.circular(eyeBaseWidth / 2),
    );

    // Eye glow
    canvas.drawRRect(leftRRect, eyeGlowPaint);
    canvas.drawRRect(rightRRect, eyeGlowPaint);

    // Eye body
    canvas.drawRRect(leftRRect, eyePaint);
    canvas.drawRRect(rightRRect, eyePaint);

    // Cute reflection glint
    if (eyeHeight > eyeBaseHeight * 0.5) {
      final glintPaint = Paint()..color = accentColor.withValues(alpha: 0.85);
      final glintRadius = eyeBaseWidth * 0.22;
      canvas.drawCircle(leftCenter + Offset(-eyeBaseWidth * 0.18, -eyeHeight * 0.22), glintRadius, glintPaint);
      canvas.drawCircle(rightCenter + Offset(-eyeBaseWidth * 0.18, -eyeHeight * 0.22), glintRadius, glintPaint);
    }
  }

  void _drawVoiceWavelets(Canvas canvas, Offset center, double radius, double audio) {
    final wavePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = accentColor.withValues(alpha: (0.4 + audio * 0.5).clamp(0.0, 1.0));

    final waveRadius = radius * (1.08 + audio * 0.25);
    final waveRect = Rect.fromCircle(center: center, radius: waveRadius);

    for (var i = 0; i < 4; i++) {
      final startAngle = (phase * math.pi * 2) + (i * math.pi / 2);
      canvas.drawArc(waveRect, startAngle, math.pi * 0.28, false, wavePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _NimmyParticleOrbPainter oldDelegate) => true;
}
