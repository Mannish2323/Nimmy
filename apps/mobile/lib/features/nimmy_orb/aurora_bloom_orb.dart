import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/nimmy_state.dart';
import 'hydro_droplet_orb.dart' show nimmyOrbStatusLabel;

/// Original Nimmy mascot: luminous glass jelly, folded-paper ears and an
/// expressive face. Audio values are measured input or decoded reply audio.
class AuroraBloomOrb extends StatefulWidget {
  const AuroraBloomOrb({
    super.key,
    required this.size,
    required this.state,
    this.audioLevel,
    this.onTap,
    this.motionEnabled = true,
    this.blinkEnabled = true,
    this.animationSpeed = 1,
    this.powerSave = false,
  });

  final double size;
  final NimmyOrbState state;
  final double? audioLevel;
  final VoidCallback? onTap;
  final bool motionEnabled;
  final bool blinkEnabled;
  final double animationSpeed;
  final bool powerSave;

  @override
  State<AuroraBloomOrb> createState() => _AuroraBloomOrbState();
}

/// Public, data-free startup animation. It fills existing initialization
/// time only; no timer or navigation prevents direct Home from opening.
class NimmyStartupJelly extends StatelessWidget {
  const NimmyStartupJelly({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AuroraBloomOrb(size: 160, state: NimmyOrbState.thinking),
      SizedBox(height: 12),
      Text('Opening Nimmy…', textDirection: TextDirection.ltr,
        style: TextStyle(color: Color(0xFFD5C2FF), fontSize: 15)),
    ],
  );
}

class _AuroraBloomOrbState extends State<AuroraBloomOrb>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion;
  bool _foreground = true;
  bool _animated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant AuroraBloomOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _foreground = state == AppLifecycleState.resumed;
    setState(_syncMotion);
  }

  void _syncMotion() {
    final speed = widget.animationSpeed.isFinite
        ? widget.animationSpeed.clamp(.5, 1.8)
        : 1.0;
    final duration = Duration(milliseconds: (4000 / speed).round());
    final changed = _motion.duration != duration;
    _motion.duration = duration;
    _animated = _foreground &&
        TickerMode.valuesOf(context).enabled &&
        !(MediaQuery.maybeOf(context)?.disableAnimations ?? false) &&
        widget.motionEnabled &&
        !widget.powerSave;
    if (_animated) {
      if (!_motion.isAnimating || changed) {
        _motion.repeat();
      }
    } else {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audioActive = widget.state == NimmyOrbState.listening ||
        widget.state == NimmyOrbState.recording ||
        widget.state == NimmyOrbState.speaking;
    final audio = audioActive && widget.audioLevel?.isFinite == true
        ? widget.audioLevel!.clamp(0.0, 1.0).toDouble()
        : null;
    return Semantics(
      label: 'Nimmy Aurora Bloom. ${nimmyOrbStatusLabel(widget.state)}',
      button: widget.onTap != null,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox.square(
            dimension: widget.size,
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('aurora_bloom_canvas'),
                painter: _BloomPainter(
                  state: widget.state,
                  motion: _motion,
                  animated: _animated,
                  blink: widget.blinkEnabled,
                  level: audio,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BloomPainter extends CustomPainter {
  _BloomPainter({
    required this.state,
    required this.motion,
    required this.animated,
    required this.blink,
    required this.level,
  }) : super(repaint: animated ? motion : null);

  final NimmyOrbState state;
  final Animation<double> motion;
  // Repaint directly on each vsync; avoid building a new painter/widget tree
  // for every frame of the jelly animation.
  double get phase => animated ? motion.value : 0;
  final bool animated;
  final bool blink;
  final double? level;

  Color get accent => switch (state) {
    NimmyOrbState.listening || NimmyOrbState.recording ||
    NimmyOrbState.wakeDetected => const Color(0xFF6DF5EC),
    NimmyOrbState.success => const Color(0xFF9DF2C4),
    NimmyOrbState.error => const Color(0xFFFF9DBA),
    NimmyOrbState.confirming => const Color(0xFFFFD9A0),
    NimmyOrbState.offline || NimmyOrbState.cancelled => const Color(0xFF9BA9C2),
    _ => const Color(0xFFC5A7FF),
  };

  bool get processing => switch (state) {
    NimmyOrbState.transcribing || NimmyOrbState.understanding ||
    NimmyOrbState.thinking || NimmyOrbState.executing => true,
    _ => false,
  };

  Paint color(Color value) => Paint()..color = value;

  void stroke(Canvas canvas, Path path, Color value, double width) {
    canvas.drawPath(
      path,
      Paint()
        ..color = value
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final scale = size.shortestSide / 240;
    if (!scale.isFinite || scale <= 0) return;
    canvas.save();
    canvas.translate((size.width - 240 * scale) / 2,
        (size.height - 240 * scale) / 2);
    canvas.scale(scale);
    final wave = animated ? math.sin(phase * 2 * math.pi) : 0.0;
    final power = level ?? 0.0;

    // A soft aurora behind the character, rather than a fake sound meter.
    const anchor = Offset(120, 125);
    final halo = Rect.fromCircle(center: anchor, radius: 113);
    canvas.drawCircle(anchor, 113, Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: .24 + power * .10),
          const Color(0xFF875DFA).withValues(alpha: .13),
          Colors.transparent],
        stops: const [0, .50, 1],
      ).createShader(halo));
    final ground = Rect.fromCenter(
      center: const Offset(120, 212), width: 136, height: 18,
    );
    canvas.drawOval(ground, Paint()
      ..shader = RadialGradient(colors: [
        const Color(0xFF070419).withValues(alpha: .62),
        Colors.transparent,
      ]).createShader(ground));

    for (var i = 0; i < 2; i++) {
      final orbit = Rect.fromCenter(
        center: const Offset(120, 129),
        width: 194 + 16.0 * i + 9 * power,
        height: 150 + 13.0 * i + 9 * power,
      );
      canvas.drawArc(orbit, -.44 + i * math.pi, 1.03, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = i == 0 ? 1.4 : .8
        ..color = accent.withValues(alpha: .25 + power * .35));
    }

    canvas.translate(120, 130 - wave * 4);
    canvas.scale(1 + .016 * wave + power * .025,
        1 - .012 * wave + power * .035);
    canvas.translate(-120, -130);

    // Asymmetric origami ears behind the jelly shell.
    for (final mirrored in [false, true]) {
      canvas.save();
      if (mirrored) {
        canvas.translate(240, 0);
        canvas.scale(-1, 1);
      }
      final ear = Path()
        ..moveTo(48, 98)
        ..quadraticBezierTo(31, 76, 38, 42)
        ..quadraticBezierTo(39, 37, 44, 41)
        ..lineTo(96, 65)
        ..lineTo(85, 103)
        ..close();
      canvas.drawPath(ear, Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFFF0E9FF), Color(0xFFB8A0FF), Color(0xFF7455CD)],
        ).createShader(ear.getBounds()));
      final fold = Path()
        ..moveTo(40, 44)
        ..lineTo(70, 78)
        ..lineTo(48, 98)
        ..close();
      canvas.drawPath(fold, color(const Color(0xFF785FBE)));
      stroke(canvas, ear, const Color(0xFFDED3FF), 1.3);
      stroke(canvas, Path()..moveTo(42, 45)..lineTo(70, 78)..lineTo(91, 68),
          const Color(0xFFFAF4FF).withValues(alpha: .8), 1.2);
      canvas.restore();
    }

    final shell = Path()
      ..moveTo(120, 59)
      ..cubicTo(170, 57, 207, 96, 207, 142)
      ..cubicTo(207, 179, 175, 201, 120, 201)
      ..cubicTo(65, 201, 33, 180, 33, 142)
      ..cubicTo(33, 96, 70, 57, 120, 59)
      ..close();
    final bounds = shell.getBounds();
    canvas.drawPath(shell, Paint()
      ..shader = const LinearGradient(
        begin: Alignment(-.7, -1), end: Alignment(.8, 1),
        colors: [Color(0xFFEDE6FF), Color(0xFF9D88EC),
          Color(0xFF6046B0), Color(0xFF35245F)],
        stops: [0, .33, .72, 1],
      ).createShader(bounds));
    canvas.save();
    canvas.clipPath(shell);
    final inner = Rect.fromCircle(center: const Offset(95, 102), radius: 120);
    canvas.drawRect(bounds, Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xAAE4DEFF), Color(0x3357EADF), Colors.transparent],
        stops: [0, .47, 1],
      ).createShader(inner));
    final face = Rect.fromCenter(center: const Offset(120, 133),
      width: 144, height: 101);
    canvas.drawRRect(RRect.fromRectAndRadius(face, const Radius.circular(52)),
      Paint()..shader = const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color(0xFF3B2F72), Color(0xFF191733), Color(0xFF302557)],
      ).createShader(face));
    final lower = Path()
      ..moveTo(31, 160)
      ..quadraticBezierTo(120, 204, 209, 159)
      ..lineTo(210, 210)
      ..lineTo(30, 210)
      ..close();
    canvas.drawPath(lower, Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Colors.transparent, accent.withValues(alpha: .20)],
      ).createShader(bounds));
    canvas.restore();
    stroke(canvas, shell, const Color(0xFFE4DCFF).withValues(alpha: .83), 1.8);
    stroke(canvas, Path()
      ..moveTo(49, 113)
      ..quadraticBezierTo(59, 80, 100, 69),
      Colors.white.withValues(alpha: .88), 4.2);
    stroke(canvas, Path()
      ..moveTo(166, 75)
      ..quadraticBezierTo(191, 93, 197, 119),
      accent.withValues(alpha: .7), 2.5);
    stroke(canvas, Path()
      ..moveTo(54, 171)
      ..quadraticBezierTo(120, 204, 187, 171),
      const Color(0xFF76F2E9).withValues(alpha: .72), 2.1);

    final blinkAmount = animated && blink
        ? math.max(0.0, 1 - (phase - .78).abs() / .045)
        : 0.0;
    final eyesClosed = state == NimmyOrbState.offline;
    final happy = state == NimmyOrbState.success;
    for (final x in [94.0, 146.0]) {
      if (happy || eyesClosed || blinkAmount > .82) {
        stroke(canvas, Path()
          ..moveTo(x - 10, 129)
          ..quadraticBezierTo(x, happy ? 113 : 137, x + 10, 129),
          const Color(0xFFDFFBFF), 3.8);
      } else {
        final h = (processing ? 18.0 : 25.0) * (1 - .86 * blinkAmount);
        final eye = Rect.fromCenter(center: Offset(x, 127), width: 18, height: h);
        canvas.drawOval(eye.inflate(3), color(accent.withValues(alpha: .15)));
        canvas.drawOval(eye, Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFFF7FCFF), Color(0xFF8AECE6)],
          ).createShader(eye));
        if (h > 7) {
          canvas.drawCircle(eye.center + const Offset(2, -3), 3,
            color(const Color(0xFF33265D)));
        }
      }
      canvas.drawOval(Rect.fromCenter(center: Offset(x, 146),
        width: 14, height: 5), color(const Color(0xFFFFA7D8).withValues(alpha: .6)));
    }

    if (state == NimmyOrbState.speaking && level != null && power > .025) {
      final mouth = Rect.fromCenter(center: const Offset(120, 151),
        width: 12 + 9 * power, height: 4 + 19 * power);
      canvas.drawOval(mouth, color(const Color(0xFF89EDE5)));
    } else if (state == NimmyOrbState.error) {
      stroke(canvas, Path()..moveTo(110, 155)
        ..quadraticBezierTo(120, 145, 130, 155), accent, 2.8);
    } else if (processing || state == NimmyOrbState.confirming) {
      canvas.drawCircle(const Offset(120, 151), 3.5, color(accent));
    } else {
      stroke(canvas, Path()..moveTo(111, 149)
        ..quadraticBezierTo(120, happy ? 165 : 158, 129, 149),
        const Color(0xFFB1F8EF), 2.8);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BloomPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.motion != motion ||
      oldDelegate.animated != animated || oldDelegate.blink != blink ||
      oldDelegate.level != level;
}
