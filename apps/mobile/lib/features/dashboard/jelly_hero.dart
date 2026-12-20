import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../companion/companion_view_controller.dart';

import '../../models/nimmy_state.dart';
import '../nimmy_orb/hydro_droplet_orb.dart';

/// The surface is playful. Audio starts through the wake phrase or Talk button.
class JellyHero extends StatefulWidget {
  const JellyHero({
    super.key,
    required this.state,
    required this.onCompanion,
    required this.onStudio,
    this.powerSave = false,
  });

  final NimmyOrbState state;
  final VoidCallback onCompanion;
  final VoidCallback onStudio;
  final bool powerSave;

  @override
  State<JellyHero> createState() => _JellyHeroState();
}

class _JellyHeroState extends State<JellyHero> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final still =
        widget.powerSave ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    final speed = still ? Duration.zero : const Duration(milliseconds: 380);
    final status = nimmyOrbStatusLabel(widget.state);
    final tint = switch (widget.state) {
      NimmyOrbState.error => const Color(0xffff929c),
      NimmyOrbState.listening ||
      NimmyOrbState.recording ||
      NimmyOrbState.success => const Color(0xff72efd5),
      NimmyOrbState.offline => const Color(0xffb6bdcf),
      _ => const Color(0xffbe9fff),
    };
    final choices = _open
        ? Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 14,
              children: [
                TextButton.icon(
                  onPressed: widget.onCompanion,
                  icon: Image.asset(
                    'assets/companion/nimmy-purple-ai-avatar.webp',
                    height: 30,
                  ),
                  label: const Text('3D companion'),
                ),
                TextButton.icon(
                  onPressed: widget.onStudio,
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Bubble Studio'),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final height = math.min(
              box.maxWidth * .75,
              MediaQuery.sizeOf(context).height < 670
                  ? 130.0
                  : (MediaQuery.sizeOf(context).height * .32).clamp(
                      174.0,
                      290.0,
                    ),
            );
            return SizedBox(
              width: box.maxWidth,
              height: height,
              child: JellySurface(
                state: widget.state,
                powerSave: widget.powerSave,
              ),
            );
          },
        ),
        if (widget.state != NimmyOrbState.idle)
          Text(
            status,
            style: TextStyle(color: tint, fontWeight: FontWeight.w600),
          ),
        TextButton.icon(
          key: const Key('jelly_fold'),
          onPressed: () => setState(() => _open = !_open),
          style: TextButton.styleFrom(foregroundColor: const Color(0xffc3bbda)),
          iconAlignment: IconAlignment.end,
          icon: AnimatedRotation(
            turns: _open ? .5 : 0,
            duration: speed,
            child: const Icon(Icons.keyboard_arrow_down, size: 18),
          ),
          label: const Text('Companion'),
        ),
        if (still)
          choices
        else
          AnimatedSize(
            duration: speed,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: choices,
          ),
      ],
    );
  }
}

/// The Android view has no network or microphone access. A drawn spring
/// remains interactive if the phone cannot create a WebGL context.
class JellySurface extends StatefulWidget {
  const JellySurface({
    super.key,
    required this.state,
    this.audioLevel,
    this.powerSave = false,
  });
  final NimmyOrbState state;
  final double? audioLevel;
  final bool powerSave;
  @override
  State<JellySurface> createState() => _JellySurfaceState();
}

class _JellySurfaceState extends State<JellySurface> {
  final _view = CompanionViewController();
  Timer? _timeout;
  double _tilt = 0;

  @override
  void initState() {
    super.initState();
    _view.addListener(_changed);
  }

  void _changed() {
    if (_view.loadState != CompanionLoadState.loading) _timeout?.cancel();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _view.removeListener(_changed);
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final motion =
        !widget.powerSave && !MediaQuery.disableAnimationsOf(context);
    final render = CompanionRenderState(
      active: active,
      state: widget.state,
      audioLevel: widget.audioLevel,
      motionEnabled: motion,
      powerSave: widget.powerSave,
    );
    _view.update(render);
    final native =
        !kIsWeb &&
        Platform.isAndroid &&
        _view.loadState != CompanionLoadState.failed;
    if (native && _view.loadState == CompanionLoadState.loading) {
      _timeout ??= Timer(const Duration(seconds: 12), _view.fail);
    }
    return Semantics(
      label: 'Nimmy jelly. Press or drag to play.',
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (native)
            AndroidView(
              viewType: 'ai.nimmy.nimmy/companion',
              creationParams: {...render.toNative(), 'jelly': true},
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: _view.attach,
              gestureRecognizers: {
                Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
              },
            ),
          if (!native || _view.loadState != CompanionLoadState.ready)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _tilt = .78),
              onTapUp: (_) => setState(() => _tilt = 0),
              onTapCancel: () => setState(() => _tilt = 0),
              onHorizontalDragUpdate: (e) => setState(
                () => _tilt = (_tilt + e.delta.dx / 82).clamp(-1.0, 1.0),
              ),
              onHorizontalDragEnd: (_) => setState(() => _tilt = 0),
              onHorizontalDragCancel: () => setState(() => _tilt = 0),
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  duration: _tilt != 0 || !motion
                      ? Duration.zero
                      : const Duration(milliseconds: 380),
                  curve: Curves.easeOutBack,
                  tween: Tween(begin: motion ? -.7 : 0, end: _tilt),
                  builder: (_, tilt, _) => CustomPaint(
                    painter: _JellyPainter(
                      tilt,
                      widget.state == NimmyOrbState.listening
                          ? const Color(0xff72efd5)
                          : const Color(0xffbe9fff),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _JellyPainter extends CustomPainter {
  const _JellyPainter(this.tilt, this.tint);
  final double tilt;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.height / 250;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(unit);
    final brush = Paint()..isAntiAlias = true;
    void pool(double x, double y, double w, double h, Color color) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(w, h);
      const rect = Rect.fromLTRB(-1, -1, 1, 1);
      brush.shader = RadialGradient(
        colors: [color, color.withAlpha(0)],
      ).createShader(rect);
      canvas.drawCircle(Offset.zero, 1, brush);
      canvas.restore();
    }

    pool(0, 4, 164, 124, tint.withAlpha(63));
    pool(0, 99, 105, 14, const Color(0x885c4bc9));
    pool(2, 97, 66, 4, const Color(0xb9afa4ff));
    // Small suspended beads follow the drag at a different depth.
    for (final bead in const [
      (-109.0, -53.0, 9.0),
      (109.0, 23.0, 6.0),
      (86.0, -80.0, 3.0),
    ]) {
      final center = Offset(bead.$1 - tilt * 8, bead.$2);
      final bounds = Rect.fromCircle(center: center, radius: bead.$3);
      brush.shader = RadialGradient(
        center: const Alignment(-.4, -.45),
        radius: .85,
        colors: [
          Colors.white,
          tint.withAlpha(142),
          const Color(0x423a3262),
          tint,
        ],
        stops: const [0, .2, .64, 1],
      ).createShader(bounds);
      canvas.drawOval(bounds, brush);
    }

    canvas.translate(tilt * 13, -4);
    canvas.rotate(tilt * .13);
    canvas.scale(1 + tilt.abs() * .055, 1 - tilt.abs() * .06);
    final shell = Path()
      ..moveTo(-94, 30)
      ..cubicTo(-92, -35, -59, -91, 1, -91)
      ..cubicTo(66, -91, 94, -25, 94, 33)
      ..cubicTo(94, 73, 50, 84, -1, 84)
      ..cubicTo(-51, 84, -96, 72, -94, 30)
      ..close();
    final bounds = shell.getBounds();
    brush.shader = RadialGradient(
      center: const Alignment(-.27, -.40),
      radius: .88,
      colors: [
        const Color(0xffdbc6ff),
        tint,
        const Color(0xff7357e7),
        const Color(0xff4431ac),
        const Color(0xff9784ff),
      ],
      stops: const [0, .27, .58, .79, 1],
    ).createShader(bounds);
    canvas.drawPath(shell, brush);
    canvas.save();
    canvas.clipPath(shell);
    pool(-34, -74, 92, 60, const Color(0xeac9f9ff));
    pool(71, -27, 42, 91, const Color(0xcaff9feb));
    pool(-79, 35, 38, 88, const Color(0xd886f8ff));
    pool(6, 81, 83, 20, const Color(0xfabcdeff));
    pool(-3, 10, 77, 56, const Color(0xcc8e6bfd));
    brush.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x99ffffff), Color(0x01ffffff)],
    ).createShader(bounds);
    canvas.drawPath(
      Path()
        ..moveTo(-80, 0)
        ..cubicTo(-56, -109, 51, -111, 76, -16)
        ..cubicTo(26, -65, -43, 24, -80, 0)
        ..close(),
      brush,
    );
    brush.shader = null;
    brush.style = PaintingStyle.stroke;
    brush.strokeCap = StrokeCap.round;
    brush.strokeWidth = 6;
    brush.color = const Color(0xdeffffff);
    canvas.drawPath(
      Path()
        ..moveTo(-58, -43)
        ..quadraticBezierTo(-47, -62, -26, -69),
      brush,
    );
    brush.strokeWidth = 3;
    brush.color = const Color(0x99ffffff);
    canvas.drawPath(
      Path()
        ..moveTo(82, 21)
        ..quadraticBezierTo(87, 53, 58, 62),
      brush,
    );
    brush.style = PaintingStyle.fill;
    brush.color = Colors.white;
    canvas.drawCircle(const Offset(-14, -72), 2.6, brush);
    canvas.restore();
    brush.style = PaintingStyle.stroke;
    brush.strokeWidth = 1.5;
    brush.shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xffffffff), Color(0x558aa5ff), Color(0xccfaf2ff)],
    ).createShader(bounds);
    canvas.drawPath(shell, brush);
    brush.style = PaintingStyle.fill;
    canvas.translate(tilt * 15, 0);
    for (final side in [-1.0, 1.0]) {
      pool(side * 47, 28, 19, 10, const Color(0x9dff9adf));
      final eye = Rect.fromCenter(
        center: Offset(side * 29, 9),
        width: 14,
        height: 30,
      );
      brush.shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xff100d31), Color(0xff302267)],
      ).createShader(eye);
      canvas.drawRRect(
        RRect.fromRectAndRadius(eye, const Radius.circular(8)),
        brush,
      );
      brush.shader = null;
      brush.color = const Color(0xfff1eaff);
      canvas.drawCircle(Offset(side * 29 - 1, 1), 2.5, brush);
    }
    brush.color = const Color(0xff2a1b58);
    brush.style = PaintingStyle.stroke;
    brush.strokeWidth = 3.5;
    canvas.drawPath(
      Path()
        ..moveTo(-8, 23)
        ..quadraticBezierTo(0, 31, 8, 23),
      brush,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_JellyPainter old) => old.tilt != tilt || old.tint != tint;
}
