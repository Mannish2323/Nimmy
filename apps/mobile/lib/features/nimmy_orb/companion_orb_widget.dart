import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../models/companion_config.dart';
import '../../models/nimmy_state.dart';

export '../../models/nimmy_state.dart';

/// 🫧 Nimmy AI Hydro Liquid Bubble & Floating Beam Particle Orb
/// Features:
/// - Translucent hydro liquid glass bubble membrane with harmonic ripples & wet specular sheen
/// - Dynamic swirling luminous micro-bubbles and ascending floating beam particles
/// - Expressive animated glowing eyes with natural blinking & state morphing
/// - Responsive to voice / audio amplitude waves
/// - Interactive finger touch tracking & particle dispersion
class CompanionOrbWidget extends StatefulWidget {
  const CompanionOrbWidget({
    super.key,
    this.size = 180,
    this.state = NimmyOrbState.idle,
    this.onTap,
    this.audioLevel = 0.0,
    this.hydroShell = true,
    this.showEyes = true,
    this.showHat,
    this.peeking = false,
    this.slimeTheme,
    this.slimeHat,
    this.eyeStyle,
    this.slimeMood,
    this.sleepMode,
  });

  final double size;
  final NimmyOrbState state;
  final VoidCallback? onTap;
  final double audioLevel;
  final bool hydroShell;
  final bool showEyes;
  final bool? showHat;
  final bool peeking;
  final SlimeTheme? slimeTheme;
  final SlimeHat? slimeHat;
  final SlimeEyeStyle? eyeStyle;
  final SlimeMood? slimeMood;
  final bool? sleepMode;

  @override
  State<CompanionOrbWidget> createState() => _CompanionOrbWidgetState();
}

class _CompanionOrbWidgetState extends State<CompanionOrbWidget>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _breath;
  late final AnimationController _orbit;
  late final AnimationController _blink;
  Timer? _blinkTimer;
  bool _blinkAllowed = false;
  bool _foreground = true;

  Offset _touchTarget = Offset.zero;
  Offset _smoothTouch = Offset.zero;
  bool _isTouching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _orbit = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 6500),
    );

    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addStatusListener(_onBlinkStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateAnimationPolicy();
  }

  @override
  void didUpdateWidget(covariant CompanionOrbWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateAnimationPolicy();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateAnimationPolicy();
  }

  void _updateAnimationPolicy() {
    final settings =
        context.read<CompanionSettingsController?>()?.config ??
        const NimmyCompanionConfig();
    final motionAllowed =
        _foreground &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !settings.batterySaverAnimation;
    _blinkAllowed = motionAllowed && settings.blinkEnabled && widget.showEyes;

    if (motionAllowed) {
      if (!_orbit.isAnimating) _orbit.repeat();
      if (settings.bounceEnabled && !_breath.isAnimating) {
        _breath.repeat(reverse: true);
      } else if (!settings.bounceEnabled) {
        _breath.stop();
      }
    } else {
      _orbit.stop();
      _breath.stop();
    }

    if (_blinkAllowed) {
      if (_blinkTimer == null && !_blink.isAnimating) _scheduleNextBlink();
    } else {
      _blinkTimer?.cancel();
      _blinkTimer = null;
      _blink.stop();
      _blink.value = 0;
    }
  }

  void _onBlinkStatus(AnimationStatus status) {
    if (!_blinkAllowed) return;
    if (status == AnimationStatus.completed) {
      _blink.reverse();
    } else if (status == AnimationStatus.dismissed) {
      _scheduleNextBlink();
    }
  }

  void _scheduleNextBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = Timer(
      Duration(milliseconds: 2800 + math.Random().nextInt(2200)),
      () {
        _blinkTimer = null;
        if (!mounted || !_blinkAllowed) return;
        _blink.forward(from: 0);
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _blinkAllowed = false;
    _blinkTimer?.cancel();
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

  CompanionSettingsController? _maybeSettings(BuildContext context) {
    try {
      return context.watch<CompanionSettingsController>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        _maybeSettings(context)?.config ?? const NimmyCompanionConfig();
    final reducedMotion =
        MediaQuery.disableAnimationsOf(context) ||
        settings.batterySaverAnimation;
    final stateLabel = widget.state.name;
    final theme = widget.slimeTheme ?? settings.theme;
    final hat = widget.slimeHat ?? settings.hat;
    final eyeStyle = widget.eyeStyle ?? settings.eyeStyle;
    final mood = widget.slimeMood ?? settings.mood;
    final isSleeping =
        (widget.sleepMode ?? settings.sleepModeEnabled) ||
        mood == SlimeMood.sleeping;

    _smoothTouch = settings.followTouch
        ? (Offset.lerp(_smoothTouch, _touchTarget, 0.18) ?? Offset.zero)
        : Offset.zero;

    return Semantics(
      button: widget.onTap != null,
      label: 'Nimmy Hydro Orb is $stateLabel',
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
              final breath = (reducedMotion || !settings.bounceEnabled)
                  ? 0.5
                  : _breath.value;
              final orbit = reducedMotion
                  ? 0.15
                  : (_orbit.value * settings.animationSpeed) % 1.0;
              final blink = settings.blinkEnabled ? _blink.value : 0.0;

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
                    hydroShell: widget.hydroShell,
                    showEyes: widget.showEyes,
                    showHat: widget.showHat,
                    peeking: widget.peeking,
                    theme: theme,
                    hat: hat,
                    eyeStyle: eyeStyle,
                    mood: mood,
                    isSleeping: isSleeping,
                    batterySaver: settings.batterySaverAnimation,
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
    required this.hydroShell,
    required this.showEyes,
    required this.showHat,
    required this.peeking,
    required this.theme,
    required this.hat,
    required this.eyeStyle,
    required this.mood,
    required this.isSleeping,
    required this.batterySaver,
  });

  final NimmyOrbState state;
  final double breath;
  final double phase;
  final double blink;
  final double audioLevel;
  final Offset touchOffset;
  final bool isTouching;
  final bool hydroShell;
  final bool showEyes;
  final bool? showHat;
  final bool peeking;
  final SlimeTheme theme;
  final SlimeHat hat;
  final SlimeEyeStyle eyeStyle;
  final SlimeMood mood;
  final bool isSleeping;
  final bool batterySaver;

  Color get primaryColor => switch (state) {
    NimmyOrbState.wakeDetected => theme.primary,
    NimmyOrbState.listening => theme.primary,
    NimmyOrbState.transcribing ||
    NimmyOrbState.understanding ||
    NimmyOrbState.thinking => const Color(0xFF8B5CF6),
    NimmyOrbState.confirming => const Color(0xFFF59E0B),
    NimmyOrbState.executing => const Color(0xFF6366F1),
    NimmyOrbState.success => const Color(0xFF10B981),
    NimmyOrbState.speaking => const Color(0xFF34D399),
    NimmyOrbState.error => const Color(0xFFF43F5E),
    NimmyOrbState.recording => const Color(0xFFEF4444),
    NimmyOrbState.cancelled || NimmyOrbState.offline => const Color(0xFF94A3B8),
    NimmyOrbState.idle => theme.primary,
  };

  Color get accentColor => switch (state) {
    NimmyOrbState.error => const Color(0xFFFB923C),
    _ => theme.accent,
  };

  double get speedMultiplier => switch (state) {
    NimmyOrbState.thinking => 2.4,
    NimmyOrbState.listening || NimmyOrbState.speaking => 2.0,
    NimmyOrbState.wakeDetected => 2.6,
    _ => 0.85,
  };

  bool get isAwake =>
      state == NimmyOrbState.wakeDetected ||
      state == NimmyOrbState.listening ||
      state == NimmyOrbState.speaking ||
      state == NimmyOrbState.thinking ||
      state == NimmyOrbState.confirming ||
      state == NimmyOrbState.executing;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide / 2) * 0.72;
    final responsiveAudio =
        (state == NimmyOrbState.listening || state == NimmyOrbState.speaking)
        ? audioLevel
        : (state == NimmyOrbState.thinking ? 0.45 : 0.18);

    // 1. Layered Ambient Chromatic Glow
    _drawAtmosphere(canvas, center, radius, responsiveAudio);

    // 2. Radiant Light Beams on Awake Command
    if (isAwake) {
      _drawRadiantBeams(canvas, center, radius, responsiveAudio);
    }

    // 3. Floating Beam Particles (Swirling & Rising on Awake Command)
    _drawFloatingBeamParticles(canvas, center, radius, responsiveAudio);

    // 4. Translucent Hydro Slime Droplet Core Body & Specular Sheen
    _drawHydroSlimeBody(canvas, center, radius, responsiveAudio);

    // 5. Hydro Liquid Bubble Membrane & Splash Antennae
    if (hydroShell) {
      _drawHydroBubbleMembrane(canvas, center, radius, responsiveAudio);
    }

    // 6. Optional Jadugar Wizard Hat, Crown, Sun Hat, or Party Hat
    final shouldShowWizardHat =
        showHat ??
        (hat == SlimeHat.wizardHat || (hat == SlimeHat.auto && isAwake));
    if (hat == SlimeHat.crown) {
      _drawRoyalCrown(canvas, center, radius);
    } else if (hat == SlimeHat.sunHat) {
      _drawSunHat(canvas, center, radius);
    } else if (hat == SlimeHat.partyHat) {
      _drawPartyHat(canvas, center, radius);
    } else if (shouldShowWizardHat && hat != SlimeHat.none) {
      _drawJadugarWizardHat(canvas, center, radius);
    }

    // 7. Expressive Starry Anime Eyes, Cheeks & Mouth
    if (showEyes) {
      _drawExpressiveEyes(canvas, center, radius);
    }

    // 8. Audio Wave Energy Ribbons
    if (state == NimmyOrbState.listening || state == NimmyOrbState.speaking) {
      _drawVoiceWavelets(canvas, center, radius, responsiveAudio);
    }
  }

  void _drawHydroSlimeBody(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    final w = radius * (0.94 + breath * 0.03 + audio * 0.06);
    final h = radius * (0.88 - breath * 0.02 + audio * 0.04);
    final domeRect = Rect.fromCenter(
      center: center + Offset(0, radius * 0.06),
      width: w * 2,
      height: h * 2,
    );

    // Water ripple base when full mascot
    if (!peeking) {
      final ripplePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF7DD3FC).withValues(alpha: 0.42);
      canvas.drawOval(
        Rect.fromCenter(
          center: center + Offset(0, h * 0.96),
          width: w * 2.1,
          height: h * 0.36,
        ),
        ripplePaint,
      );
    }

    // Glossy water-droplet dome silhouette
    final slimePath = Path()
      ..moveTo(center.dx - w * 0.96, center.dy + h * 0.38)
      ..cubicTo(
        center.dx - w * 0.98,
        center.dy - h * 0.56,
        center.dx - w * 0.52,
        center.dy - h * 0.96,
        center.dx,
        center.dy - h * 0.96,
      )
      ..cubicTo(
        center.dx + w * 0.52,
        center.dy - h * 0.96,
        center.dx + w * 0.98,
        center.dy - h * 0.56,
        center.dx + w * 0.96,
        center.dy + h * 0.38,
      )
      ..cubicTo(
        center.dx + w * 0.92,
        center.dy + h * 0.88,
        center.dx + w * 0.46,
        center.dy + h * 0.96,
        center.dx,
        center.dy + h * 0.96,
      )
      ..cubicTo(
        center.dx - w * 0.46,
        center.dy + h * 0.96,
        center.dx - w * 0.92,
        center.dy + h * 0.88,
        center.dx - w * 0.96,
        center.dy + h * 0.38,
      )
      ..close();

    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          -0.28 + touchOffset.dx * 0.22,
          -0.38 + touchOffset.dy * 0.22,
        ),
        radius: 0.95,
        colors: [
          const Color(0xFFE0F7FF).withValues(alpha: 0.95),
          primaryColor.withValues(alpha: 0.90),
          theme.deep.withValues(alpha: 0.94),
          const Color(0xFF071B30).withValues(alpha: 0.96),
        ],
        stops: const [0.0, 0.32, 0.74, 1.0],
      ).createShader(domeRect);

    canvas.drawPath(slimePath, bodyPaint);

    // Top splash droplet antennae
    final dropPaint = Paint()
      ..color = primaryColor.withValues(alpha: 0.88)
      ..style = PaintingStyle.fill;
    final dropStroke = Paint()
      ..color = const Color(0xFFE0F2FE).withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final antCenter = Offset(center.dx + w * 0.04, center.dy - h * 1.12);
    canvas.drawOval(
      Rect.fromCenter(center: antCenter, width: w * 0.16, height: h * 0.42),
      dropPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: antCenter, width: w * 0.16, height: h * 0.42),
      dropStroke,
    );

    // Cute bubbly droplet hands
    final handY = peeking ? center.dy + h * 0.76 : center.dy + h * 0.66;
    for (final side in [-1.0, 1.0]) {
      final hc = Offset(center.dx + side * w * 0.62, handY);
      canvas.drawOval(
        Rect.fromCenter(center: hc, width: w * 0.36, height: h * 0.26),
        dropPaint,
      );
      canvas.drawOval(
        Rect.fromCenter(center: hc, width: w * 0.36, height: h * 0.26),
        dropStroke,
      );
    }
  }

  void _drawJadugarWizardHat(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.translate(center.dx + radius * 0.12, center.dy - radius * 0.78);
    canvas.rotate(0.14);

    final hatPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4338CA), Color(0xFF1E1B4B), Color(0xFF0F172A)],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));

    final brimRect = Rect.fromCenter(
      center: Offset.zero,
      width: radius * 1.28,
      height: radius * 0.34,
    );
    canvas.drawOval(brimRect, hatPaint);
    canvas.drawOval(
      brimRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radius * 0.04).clamp(1.2, 2.5)
        ..color = const Color(0xFFFBBF24),
    );

    final cone = Path()
      ..moveTo(-radius * 0.42, -radius * 0.04)
      ..quadraticBezierTo(
        -radius * 0.14,
        -radius * 0.56,
        radius * 0.34,
        -radius * 0.76,
      )
      ..quadraticBezierTo(
        radius * 0.26,
        -radius * 0.34,
        radius * 0.42,
        -radius * 0.04,
      )
      ..close();
    canvas.drawPath(cone, hatPaint);

    // Star glints on hat
    final starPaint = Paint()..color = const Color(0xFFFDE047);
    canvas.drawCircle(
      Offset(radius * 0.34, -radius * 0.74),
      radius * 0.08,
      starPaint,
    );
    canvas.drawCircle(
      Offset(-radius * 0.04, -radius * 0.36),
      radius * 0.045,
      starPaint,
    );
    canvas.restore();
  }

  void _drawRoyalCrown(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.translate(center.dx, center.dy - radius * 0.92);
    final crownPaint = Paint()
      ..shader =
          const LinearGradient(
            colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
          ).createShader(
            Rect.fromCircle(center: Offset.zero, radius: radius * 0.5),
          );
    final crown = Path()
      ..moveTo(-radius * 0.36, 0)
      ..lineTo(-radius * 0.42, -radius * 0.34)
      ..lineTo(-radius * 0.16, -radius * 0.14)
      ..lineTo(0, -radius * 0.44)
      ..lineTo(radius * 0.16, -radius * 0.14)
      ..lineTo(radius * 0.42, -radius * 0.34)
      ..lineTo(radius * 0.36, 0)
      ..close();
    canvas.drawPath(crown, crownPaint);
    canvas.drawCircle(
      Offset(0, -radius * 0.12),
      radius * 0.06,
      Paint()..color = const Color(0xFF38BDF8),
    );
    canvas.restore();
  }

  void _drawSunHat(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.translate(center.dx, center.dy - radius * 0.80);
    canvas.rotate(-0.08);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: radius * 1.38,
        height: radius * 0.34,
      ),
      Paint()..color = const Color(0xFFF59E0B),
    );
    final dome = Path()
      ..moveTo(-radius * 0.42, -radius * 0.04)
      ..quadraticBezierTo(0, -radius * 0.54, radius * 0.42, -radius * 0.04)
      ..close();
    canvas.drawPath(dome, Paint()..color = const Color(0xFFFBBF24));
    canvas.restore();
  }

  void _drawPartyHat(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.translate(center.dx + radius * 0.08, center.dy - radius * 0.78);
    canvas.rotate(0.16);
    final cone = Path()
      ..moveTo(-radius * 0.32, 0)
      ..lineTo(0, -radius * 0.72)
      ..lineTo(radius * 0.32, 0)
      ..close();
    canvas.drawPath(cone, Paint()..color = const Color(0xFFEC4899));
    canvas.drawCircle(
      Offset(0, -radius * 0.72),
      radius * 0.10,
      Paint()..color = const Color(0xFFFDE047),
    );
    canvas.restore();
  }

  void _drawAtmosphere(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    final glowRadius = radius * (1.36 + breath * 0.08 + audio * 0.22);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primaryColor.withValues(
            alpha: (isAwake ? 0.40 : 0.24) + audio * 0.15,
          ),
          accentColor.withValues(alpha: isAwake ? 0.22 : 0.10),
          Colors.transparent,
        ],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));

    canvas.drawCircle(center, glowRadius, glowPaint);
  }

  void _drawRadiantBeams(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    const beamCount = 12;
    final beamLength = radius * (1.45 + audio * 0.4);
    final beamPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < beamCount; i++) {
      final angle =
          (phase * math.pi * 2 * 0.4) + (i * (math.pi * 2 / beamCount));
      final innerDist = radius * 0.65;
      final outerDist =
          innerDist +
          (beamLength - innerDist) * (0.6 + 0.4 * math.sin(phase * 4 + i));

      final p1 =
          center +
          Offset(math.cos(angle) * innerDist, math.sin(angle) * innerDist);
      final p2 =
          center +
          Offset(math.cos(angle) * outerDist, math.sin(angle) * outerDist);

      beamPaint.shader = LinearGradient(
        colors: [
          accentColor.withValues(alpha: 0.6 + audio * 0.3),
          Colors.transparent,
        ],
      ).createShader(Rect.fromPoints(p1, p2));

      canvas.drawLine(p1, p2, beamPaint);
    }
  }

  void _drawFloatingBeamParticles(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    final rng = math.Random(1994);
    final particleCount = batterySaver ? 14 : (isAwake ? 120 : 36);

    for (var i = 0; i < particleCount; i++) {
      final baseAngle = rng.nextDouble() * math.pi * 2;
      final distanceRatio = isAwake
          ? (0.45 + rng.nextDouble() * 0.95)
          : (0.50 + rng.nextDouble() * 0.52);
      final orbitSpeed = (0.5 + rng.nextDouble() * 0.9) * speedMultiplier;
      final direction = i % 3 == 0 ? -1.0 : 1.0;

      final upwardDrift = isAwake
          ? ((phase * orbitSpeed * 1.6 + (i * 0.05)) % 1.0) * (radius * 0.85) -
                (radius * 0.42)
          : math.sin(phase * math.pi * 2 + i) * (radius * 0.06);

      final angle = baseAngle + phase * math.pi * 2 * orbitSpeed * direction;

      var dist = radius * distanceRatio * (1.0 + breath * 0.05 + audio * 0.28);
      var px = center.dx + math.cos(angle) * dist;
      var py = center.dy + math.sin(angle) * dist * 0.85 - upwardDrift;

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

      final depthFactor = (math.sin(angle + i) + 1.0) / 2.0;
      final pRadius =
          (1.2 + rng.nextDouble() * 2.4) *
          (0.8 + depthFactor * 0.6 + (isAwake ? 0.3 : 0.0));
      final pColor = Color.lerp(
        primaryColor.withValues(
          alpha: (isAwake ? 0.55 : 0.34) + depthFactor * 0.45,
        ),
        accentColor.withValues(alpha: 0.95),
        rng.nextDouble() * 0.7,
      )!;

      if (isAwake && i % 2 == 0) {
        final tailLength =
            (6.0 + rng.nextDouble() * 12.0) * (1.0 + audio * 0.8);
        final tailPaint = Paint()
          ..color = pColor.withValues(alpha: 0.45)
          ..strokeWidth = pRadius * 0.7
          ..strokeCap = StrokeCap.round;

        final tailOffset = Offset(
          math.cos(angle - 0.2 * direction) * tailLength,
          math.sin(angle - 0.2 * direction) * tailLength + (upwardDrift * 0.15),
        );
        canvas.drawLine(
          Offset(px, py),
          Offset(px - tailOffset.dx, py - tailOffset.dy),
          tailPaint,
        );
      }

      final pPaint = Paint()
        ..color = pColor
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(px, py), pRadius, pPaint);
    }
  }

  void _drawHydroBubbleMembrane(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    final membraneRadius = radius * (0.90 + breath * 0.03 + audio * 0.06);
    final wobbleAmp =
        radius * (isAwake ? 0.032 : 0.016) * (1.0 + (isTouching ? 0.6 : 0.0));
    const segments = 48;
    final path = Path();

    for (var i = 0; i <= segments; i++) {
      final theta = (i / segments) * math.pi * 2;
      final wave =
          math.sin(theta * 3 + phase * math.pi * 2 * speedMultiplier) *
              wobbleAmp +
          math.cos(theta * 5 - phase * math.pi * 4) * (wobbleAmp * 0.45);
      final r = membraneRadius + wave;
      final pt = center + Offset(math.cos(theta) * r, math.sin(theta) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();

    final membraneRect = Rect.fromCircle(
      center: center,
      radius: membraneRadius,
    );

    // Translucent liquid caustic interior sheen
    final glassPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          -0.35 + touchOffset.dx * 0.25,
          -0.4 + touchOffset.dy * 0.25,
        ),
        radius: 1.05,
        colors: [
          Colors.white.withValues(alpha: 0.24),
          primaryColor.withValues(alpha: 0.14),
          accentColor.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.22),
        ],
        stops: const [0.0, 0.45, 0.78, 1.0],
      ).createShader(membraneRect);
    canvas.drawPath(path, glassPaint);

    // Iridescent Fresnel liquid rim
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (radius * 0.032).clamp(1.2, 2.8)
      ..shader = SweepGradient(
        colors: [
          Colors.white.withValues(alpha: 0.85),
          primaryColor.withValues(alpha: 0.85),
          accentColor.withValues(alpha: 0.85),
          Colors.white.withValues(alpha: 0.35),
          Colors.white.withValues(alpha: 0.85),
        ],
        transform: GradientRotation(phase * math.pi * 2 * speedMultiplier),
      ).createShader(membraneRect);
    canvas.drawPath(path, rimPaint);

    // Buoyant micro-droplets inside the hydro membrane
    final microPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = Colors.white.withValues(alpha: 0.55);
    for (var d = 0; d < 6; d++) {
      final rise = ((phase * 1.4 + d * 0.17) % 1.0);
      final dx =
          center.dx +
          math.sin(d * 2.1 + phase * 6.28) * (membraneRadius * 0.45);
      final dy =
          center.dy + membraneRadius * 0.45 - rise * (membraneRadius * 0.9);
      final dr = (radius * 0.032) * (0.7 + (d % 3) * 0.25);
      canvas.drawCircle(Offset(dx, dy), dr, microPaint);
    }

    // Crisp top-left wet specular highlight arc
    final specularPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (radius * 0.055).clamp(1.6, 4.2)
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.72);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: membraneRadius * 0.82),
      math.pi * 1.12,
      math.pi * 0.32,
      false,
      specularPaint,
    );
  }

  void _drawExpressiveEyes(Canvas canvas, Offset center, double radius) {
    final eyeSpacing = radius * 0.32;
    final eyeBaseWidth = radius * 0.22;
    final eyeBaseHeight = radius * 0.26;

    final eyeHeight = (1.0 - blink) * eyeBaseHeight;
    final isBlinking = blink > 0.85;

    final pupilOffset = Offset(
      touchOffset.dx * (eyeBaseWidth * 0.35),
      touchOffset.dy * (eyeBaseHeight * 0.30),
    );

    final leftCenter =
        center +
        Offset(-eyeSpacing + pupilOffset.dx, radius * 0.02 + pupilOffset.dy);
    final rightCenter =
        center +
        Offset(eyeSpacing + pupilOffset.dx, radius * 0.02 + pupilOffset.dy);

    // Rosy pink cheek blush
    final blushPaint = Paint()
      ..color = const Color(0xFFFB7185).withValues(alpha: 0.55);
    canvas.drawOval(
      Rect.fromCenter(
        center: leftCenter + Offset(-eyeBaseWidth * 0.45, eyeBaseHeight * 0.62),
        width: eyeBaseWidth * 0.72,
        height: eyeBaseHeight * 0.32,
      ),
      blushPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: rightCenter + Offset(eyeBaseWidth * 0.45, eyeBaseHeight * 0.62),
        width: eyeBaseWidth * 0.72,
        height: eyeBaseHeight * 0.32,
      ),
      blushPaint,
    );

    // Cute mouth beneath eyes
    final mouthCenter = center + Offset(pupilOffset.dx * 0.6, radius * 0.26);
    if (state == NimmyOrbState.listening || mood == SlimeMood.surprised) {
      canvas.drawOval(
        Rect.fromCenter(
          center: mouthCenter,
          width: radius * 0.14,
          height: radius * 0.18,
        ),
        Paint()..color = const Color(0xFF881337),
      );
    } else if (mood == SlimeMood.sad || mood == SlimeMood.angry) {
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthCenter + Offset(0, radius * 0.06),
          width: radius * 0.20,
          height: radius * 0.14,
        ),
        math.pi + 0.2,
        math.pi - 0.4,
        false,
        Paint()
          ..color = const Color(0xFF0F172A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    } else if (isSleeping ||
        state == NimmyOrbState.offline ||
        state == NimmyOrbState.cancelled) {
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthCenter,
          width: radius * 0.18,
          height: radius * 0.08,
        ),
        0.1,
        math.pi - 0.2,
        false,
        Paint()
          ..color = const Color(0xFF0F172A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthCenter,
          width: radius * 0.22,
          height: radius * 0.18,
        ),
        0,
        math.pi,
        true,
        Paint()..color = const Color(0xFF881337),
      );
    }

    if (isBlinking ||
        isSleeping ||
        state == NimmyOrbState.offline ||
        state == NimmyOrbState.cancelled) {
      final slitPaint = Paint()
        ..color = const Color(0xFF0F172A)
        ..strokeWidth = (radius * 0.045).clamp(1.8, 3.2)
        ..strokeCap = StrokeCap.round;

      canvas.drawLine(
        leftCenter - Offset(eyeBaseWidth * 0.5, 0),
        leftCenter + Offset(eyeBaseWidth * 0.5, 0),
        slitPaint,
      );
      canvas.drawLine(
        rightCenter - Offset(eyeBaseWidth * 0.5, 0),
        rightCenter + Offset(eyeBaseWidth * 0.5, 0),
        slitPaint,
      );
      return;
    }

    if (state == NimmyOrbState.success ||
        state == NimmyOrbState.speaking ||
        mood == SlimeMood.excited ||
        eyeStyle == SlimeEyeStyle.happy) {
      final happyPaint = Paint()
        ..color = const Color(0xFF0F172A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (radius * 0.05).clamp(2.0, 3.8)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final leftArrow = Path()
        ..moveTo(
          leftCenter.dx - eyeBaseWidth * 0.45,
          leftCenter.dy - eyeBaseHeight * 0.35,
        )
        ..lineTo(leftCenter.dx + eyeBaseWidth * 0.4, leftCenter.dy)
        ..lineTo(
          leftCenter.dx - eyeBaseWidth * 0.45,
          leftCenter.dy + eyeBaseHeight * 0.35,
        );
      final rightArrow = Path()
        ..moveTo(
          rightCenter.dx + eyeBaseWidth * 0.45,
          rightCenter.dy - eyeBaseHeight * 0.35,
        )
        ..lineTo(rightCenter.dx - eyeBaseWidth * 0.4, rightCenter.dy)
        ..lineTo(
          rightCenter.dx + eyeBaseWidth * 0.45,
          rightCenter.dy + eyeBaseHeight * 0.35,
        );

      canvas.drawPath(leftArrow, happyPaint);
      canvas.drawPath(rightArrow, happyPaint);
      return;
    }

    final eyeShaderPaint = Paint()..color = const Color(0xFF0F172A);
    final irisGlowPaint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (radius * 0.032).clamp(1.2, 2.6)
      ..strokeCap = StrokeCap.round;

    for (final ec in [leftCenter, rightCenter]) {
      final oval = Rect.fromCenter(
        center: ec,
        width: eyeBaseWidth,
        height: eyeHeight,
      );
      canvas.drawOval(oval, eyeShaderPaint);
      if (eyeStyle == SlimeEyeStyle.starry) {
        canvas.drawArc(
          Rect.fromCenter(
            center: ec + Offset(0, eyeHeight * 0.08),
            width: eyeBaseWidth * 0.68,
            height: eyeHeight * 0.62,
          ),
          0.25,
          math.pi - 0.5,
          false,
          irisGlowPaint,
        );
      }
      canvas.drawCircle(
        ec + Offset(-eyeBaseWidth * 0.22, -eyeHeight * 0.22),
        eyeBaseWidth * 0.24,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        ec + Offset(eyeBaseWidth * 0.22, eyeHeight * 0.16),
        eyeBaseWidth * 0.12,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }
  }

  void _drawVoiceWavelets(
    Canvas canvas,
    Offset center,
    double radius,
    double audio,
  ) {
    final wavePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = accentColor.withValues(
        alpha: (0.4 + audio * 0.5).clamp(0.0, 1.0),
      );

    final waveRadius = radius * (1.08 + audio * 0.25);
    final waveRect = Rect.fromCircle(center: center, radius: waveRadius);

    for (var i = 0; i < 4; i++) {
      final startAngle = (phase * math.pi * 2) + (i * math.pi / 2);
      canvas.drawArc(waveRect, startAngle, math.pi * 0.28, false, wavePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _NimmyParticleOrbPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.breath != breath ||
      oldDelegate.phase != phase ||
      oldDelegate.blink != blink ||
      oldDelegate.audioLevel != audioLevel ||
      oldDelegate.touchOffset != touchOffset ||
      oldDelegate.isTouching != isTouching ||
      oldDelegate.hydroShell != hydroShell ||
      oldDelegate.showEyes != showEyes ||
      oldDelegate.showHat != showHat ||
      oldDelegate.peeking != peeking ||
      oldDelegate.theme != theme ||
      oldDelegate.hat != hat ||
      oldDelegate.eyeStyle != eyeStyle ||
      oldDelegate.mood != mood ||
      oldDelegate.isSleeping != isSleeping ||
      oldDelegate.batterySaver != batterySaver;
}
