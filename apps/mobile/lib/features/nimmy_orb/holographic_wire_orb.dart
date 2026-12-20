import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/nimmy_state.dart';
import 'hydro_droplet_orb.dart' show nimmyOrbStatusLabel;

/// Procedural projected sphere, not a loaded character model. All motion and
/// audio level are derived from real assistant state, never fake telemetry.
class HolographicWireOrb extends StatelessWidget {
  const HolographicWireOrb({super.key, required this.size, required this.state,
    this.audioLevel, this.onTap, this.reduceMotion = false});
  final double size;
  final NimmyOrbState state;
  final double? audioLevel;
  final VoidCallback? onTap;
  final bool reduceMotion;

  Color get _color => switch (state) {
    NimmyOrbState.error => const Color(0xFFFFA099),
    NimmyOrbState.confirming => const Color(0xFFFFD49C),
    NimmyOrbState.thinking || NimmyOrbState.understanding ||
      NimmyOrbState.executing => const Color(0xFFBAACFF),
    NimmyOrbState.offline || NimmyOrbState.cancelled => const Color(0xFF829AA6),
    _ => const Color(0xFF87E9DF),
  };

  @override
  Widget build(BuildContext context) {
    final reduced = reduceMotion ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false) ||
        !TickerMode.valuesOf(context).enabled;
    final level = audioLevel?.isFinite == true
        ? audioLevel!.clamp(0.0, 1.0).toDouble() : 0.0;
    return Semantics(
      label: 'Nimmy holographic orb. ${nimmyOrbStatusLabel(state)}',
      button: onTap != null,
      onTap: onTap,
      child: ExcludeSemantics(child: GestureDetector(
        onTap: onTap, behavior: HitTestBehavior.opaque,
        child: SizedBox.square(
          dimension: size,
          child: RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: state.index * .17),
              duration: reduced ? Duration.zero : const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              builder: (_, phase, child) => CustomPaint(
                painter: _SpherePainter(_color, phase, level), child: child),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      )),
    );
  }
}

class _SpherePainter extends CustomPainter {
  const _SpherePainter(this.color, this.phase, this.level);
  final Color color;
  final double phase, level;
  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * (.32 + .025 * level);
    if (r <= 0 || !r.isFinite) return;
    final c = size.center(Offset.zero);
    final glow = Paint()..shader = RadialGradient(
      colors: [color.withValues(alpha: .17), color.withValues(alpha: .06),
        color.withValues(alpha: 0)], stops: const [0, .53, 1],
    ).createShader(Rect.fromCircle(center: c, radius: r * 1.55));
    canvas.drawCircle(c, r * 1.55, glow);
    final line = Paint()..style = PaintingStyle.stroke..strokeWidth = .85
      ..color = color.withValues(alpha: .7);
    final dim = Paint()..style = PaintingStyle.stroke..strokeWidth = .65
      ..color = color.withValues(alpha: .14);
    final ring = Paint()..style = PaintingStyle.stroke..strokeWidth = .8
      ..color = color.withValues(alpha: .29);
    canvas.drawCircle(c, r * 1.18, ring);
    canvas.drawCircle(c, r * 1.35, dim);
    (Offset, double) project(double lat, double lon) {
      final x = math.cos(lat) * math.cos(lon + phase);
      final y = math.sin(lat);
      final z = math.cos(lat) * math.sin(lon + phase);
      const tilt = .37;
      final depth = y * math.sin(tilt) + z * math.cos(tilt);
      final p = c + Offset(x, y * math.cos(tilt) - z * math.sin(tilt)) *
          r * (1 + depth * .05);
      return (p, depth);
    }
    void curve((Offset, double) Function(double) at) {
      var previous = at(0);
      for (var i = 1; i <= 48; i++) {
        final current = at(i / 48);
        canvas.drawLine(previous.$1, current.$1,
          previous.$2 + current.$2 >= 0 ? line : dim);
        previous = current;
      }
    }
    for (var i = -3; i <= 3; i++) {
      curve((t) => project(i * math.pi / 8, t * 2 * math.pi));
    }
    for (var i = 0; i < 14; i++) {
      curve((t) => project((t - .5) * math.pi, i * math.pi / 7));
    }
    canvas.drawCircle(c, r * .035, Paint()..color = color);
    final base = Rect.fromCenter(center: c + Offset(0, r * 1.22),
      width: r * 2.6, height: r * .30);
    canvas.drawOval(base, ring);
    canvas.drawOval(base.deflate(r * .08), dim);
  }
  @override
  bool shouldRepaint(covariant _SpherePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.phase != phase || oldDelegate.level != level;
}
