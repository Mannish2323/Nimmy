import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../models/companion_config.dart';
import '../../models/nimmy_state.dart';
import 'hydro_droplet_motion.dart';

String nimmyOrbStatusLabel(NimmyOrbState state) => switch (state) {
  NimmyOrbState.idle => 'Ready',
  NimmyOrbState.wakeDetected => 'Wake detected',
  NimmyOrbState.listening => 'Listening',
  NimmyOrbState.transcribing => 'Finishing transcript',
  NimmyOrbState.understanding || NimmyOrbState.thinking => 'Thinking',
  NimmyOrbState.confirming => 'Review action',
  NimmyOrbState.executing => 'Completing action',
  NimmyOrbState.success => 'Action completed',
  NimmyOrbState.speaking => 'Speaking',
  NimmyOrbState.error => 'Needs attention',
  NimmyOrbState.cancelled => 'Cancelled',
  NimmyOrbState.recording => 'Recording',
  NimmyOrbState.offline => 'Offline',
};

/// Separate translucent drops; no filled shell or synthetic audio waveform.
class HydroDropletOrb extends StatefulWidget {
  const HydroDropletOrb({
    super.key,
    required this.size,
    required this.state,
    required this.theme,
    required this.animationSpeed,
    required this.breathingEnabled,
    required this.followTouch,
    required this.batterySaver,
    this.audioLevel,
    this.dragDeformation,
    this.onTap,
  });
  final double size;
  final NimmyOrbState state;
  final SlimeTheme theme;
  final double animationSpeed;
  final bool breathingEnabled;
  final bool followTouch;
  final bool batterySaver;
  final double? audioLevel;
  final Offset? dragDeformation;
  final VoidCallback? onTap;
  @override
  State<HydroDropletOrb> createState() => _HydroDropletOrbState();
}

class _HydroDropletOrbState extends State<HydroDropletOrb>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _motion = HydroDropletMotion();
  late final Ticker _ticker;
  late final ui.Image _sprite;
  late _DropletField _field;
  Duration? _lastElapsed;
  bool _motionAllowed = false;
  bool _foreground = true;

  int get _particleCount => (widget.size * 4.2).round().clamp(280, 960);

  @override
  void initState() {
    super.initState();
    _field = _DropletField(_particleCount);
    _sprite = _createDropletSprite();
    _motion.setAudioLevel(widget.audioLevel, settle: true);
    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updatePolicy();
  }

  @override
  void didUpdateWidget(covariant HydroDropletOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_field.count != _particleCount) _field = _DropletField(_particleCount);
    if (oldWidget.state != widget.state) _motion.react();
    _updatePolicy();
    _motion.setAudioLevel(widget.audioLevel, settle: !_motionAllowed);
    if (!widget.followTouch) {
      _motion.release(immediately: true);
    } else if (widget.dragDeformation != null) {
      _motion.touch(widget.dragDeformation!, immediately: !_motionAllowed);
    } else if (oldWidget.dragDeformation != null) {
      _motion.release(immediately: !_motionAllowed);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updatePolicy();
  }

  void _updatePolicy() {
    final allowed =
        _foreground &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !widget.batterySaver;
    if (allowed == _motionAllowed) return;
    _motionAllowed = allowed;
    _lastElapsed = null;
    if (allowed) {
      if (!_ticker.isActive) _ticker.start();
    } else {
      _ticker.stop();
      _motion.settle();
    }
  }

  void _onTick(Duration elapsed) {
    final previous = _lastElapsed;
    _lastElapsed = elapsed;
    if (previous == null) return;
    _motion.advance(
      (elapsed - previous).inMicroseconds / Duration.microsecondsPerSecond,
      speed: widget.animationSpeed,
    );
  }

  void _touch(Offset point) {
    if (!widget.followTouch) return;
    final radius = widget.size * 0.37;
    _motion.touch(
      (point - Offset(widget.size / 2, widget.size / 2)) / radius,
      immediately: !_motionAllowed,
    );
  }

  void _release() => _motion.release(immediately: !_motionAllowed);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _motion.dispose();
    _sprite.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audioActive =
        widget.state == NimmyOrbState.listening ||
        widget.state == NimmyOrbState.speaking;
    final measured = audioActive && widget.audioLevel?.isFinite == true;
    return Semantics(
      label: 'Nimmy water droplets',
      value:
          '${nimmyOrbStatusLabel(widget.state)}. '
          '${measured ? 'Relative audio level available' : 'Activity animation; no audio level'}',
      button: widget.onTap != null,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onPanDown: widget.followTouch ? (e) => _touch(e.localPosition) : null,
          onPanUpdate: widget.followTouch
              ? (e) => _touch(e.localPosition)
              : null,
          onPanEnd: widget.followTouch ? (_) => _release() : null,
          onPanCancel: widget.followTouch ? _release : null,
          child: RepaintBoundary(
            child: SizedBox.square(
              dimension: widget.size,
              child: CustomPaint(
                key: const ValueKey('nimmy_droplet_canvas'),
                painter: _DropletPainter(
                  motion: _motion,
                  field: _field,
                  sprite: _sprite,
                  state: widget.state,
                  theme: widget.theme,
                  breathing: widget.breathingEnabled,
                  measured: measured,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

ui.Image _createDropletSprite() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final body = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(14, 13),
      16,
      const [
        Color(0xF5FFFFFF),
        Color(0xB8FFFFFF),
        Color(0x20FFFFFF),
        Color(0x00FFFFFF),
      ],
      const [0, 0.40, 0.82, 1],
    );
  canvas.drawCircle(const Offset(16, 16), 15, body);
  canvas.drawOval(
    const Rect.fromLTWH(8, 6, 8, 5),
    Paint()..color = const Color(0xDAFFFFFF),
  );
  final picture = recorder.endRecording();
  final sprite = picture.toImageSync(32, 32);
  picture.dispose();
  return sprite;
}

class _DropletField {
  _DropletField(this.count)
    : seeds = Float64List(count * 4),
      projected = Float64List(count * 4),
      transforms = Float32List(count * 4),
      rects = Float32List(count * 4),
      colors = Int32List(count),
      order = List<int>.generate(count, (i) => i) {
    const golden = 2.399963229728653;
    for (var i = 0; i < count; i++) {
      final y = 1 - 2 * (i + 0.5) / count;
      final radial = math.sqrt(1 - y * y);
      final angle = i * golden;
      final inset = i % 7 == 0 ? 0.83 : 1.0;
      final k = i * 4;
      seeds[k] = math.cos(angle) * radial * inset;
      seeds[k + 1] = y * inset;
      seeds[k + 2] = math.sin(angle) * radial * inset;
      seeds[k + 3] = 0.75 + ((i * 37) % 101) / 200;
      rects[k + 2] = 32;
      rects[k + 3] = 32;
    }
  }
  final int count;
  final Float64List seeds;
  final Float64List projected;
  final Float32List transforms;
  final Float32List rects;
  final Int32List colors;
  final List<int> order;
  final Int32List palette = Int32List(32 * 8);
  int? _paletteKey;

  void updatePalette(Color base) {
    final key = base.toARGB32();
    if (_paletteKey == key) return;
    _paletteKey = key;
    for (var depth = 0; depth < 32; depth++) {
      final d = depth / 31;
      for (var light = 0; light < 8; light++) {
        final tint = Color.lerp(
          base,
          const Color(0xFFE8FFFF),
          (0.10 + d * 0.16 + light / 7 * 0.42).clamp(0.0, 1.0),
        )!;
        palette[depth * 8 + light] = tint
            .withValues(alpha: 0.055 + d * d * 0.91)
            .toARGB32();
      }
    }
  }
}

class _DropletPainter extends CustomPainter {
  _DropletPainter({
    required this.motion,
    required this.field,
    required this.sprite,
    required this.state,
    required this.theme,
    required this.breathing,
    required this.measured,
  }) : super(repaint: motion);
  final HydroDropletMotion motion;
  final _DropletField field;
  final ui.Image sprite;
  final NimmyOrbState state;
  final SlimeTheme theme;
  final bool breathing;
  final bool measured;
  final Paint _paint = Paint()..isAntiAlias = true;

  Color get _color {
    final aqua = Color.lerp(const Color(0xFF6BE7ED), theme.primary, 0.32)!;
    return switch (state) {
      NimmyOrbState.error => Color.lerp(aqua, const Color(0xFFF6B783), 0.55)!,
      NimmyOrbState.success => Color.lerp(aqua, const Color(0xFFA0F1BA), 0.35)!,
      NimmyOrbState.offline ||
      NimmyOrbState.cancelled => const Color(0xFF8AAAB0),
      _ => aqua,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide * 0.37;
    final center = size.center(Offset.zero);
    final phase = motion.phase;
    final activity = switch (state) {
      NimmyOrbState.thinking || NimmyOrbState.understanding => 1.5,
      NimmyOrbState.executing || NimmyOrbState.transcribing => 1.2,
      _ => 0.65,
    };
    final angle = phase * 0.16 * activity;
    final ca = math.cos(angle);
    final sa = math.sin(angle);
    final tilt = math.sin(phase * 0.17) * 0.14;
    final ct = math.cos(tilt);
    final st = math.sin(tilt);
    final breath = breathing ? math.sin(phase * 1.4) * 0.018 : 0.0;
    final input = measured ? motion.energy : 0.0;
    final reaction =
        (state == NimmyOrbState.success || state == NimmyOrbState.wakeDetected)
        ? math.exp(-motion.reactionAge * 4) *
              math.sin(motion.reactionAge * 10) *
              0.05
        : 0.0;
    final touch = motion.displacement;
    field.updatePalette(_color);
    for (var i = 0; i < field.count; i++) {
      final k = i * 4;
      final sx = field.seeds[k];
      final sy = field.seeds[k + 1];
      final sz = field.seeds[k + 2];
      final x = sx * ca + sz * sa;
      final zr = sz * ca - sx * sa;
      final y = sy * ct - zr * st;
      final z = sy * st + zr * ct;
      final near = (z + 1) * 0.5;
      final ripple = math.sin(sy * 6 + sx * 4 + phase * 2) * input * 0.045;
      final scale = 1 + breath + reaction + input * 0.08 + ripple;
      final pull = (x * touch.dx + y * touch.dy) * 0.10;
      final px = x * scale + touch.dx * (0.16 + near * 0.09) + touch.dx * pull;
      final py = y * scale + touch.dy * (0.16 + near * 0.09) + touch.dy * pull;
      final perspective = 1 / (1 - z * 0.18);
      field.projected[k] = center.dx + px * radius * perspective;
      field.projected[k + 1] = center.dy + py * radius * perspective;
      field.projected[k + 2] = z;
      field.projected[k + 3] = math.max(0, -x * 0.42 - y * 0.55 + z * 0.72);
    }
    field.order.sort(
      (a, b) =>
          field.projected[a * 4 + 2].compareTo(field.projected[b * 4 + 2]),
    );
    final baseGrain = (size.shortestSide / 180).clamp(0.62, 1.40);
    for (var draw = 0; draw < field.count; draw++) {
      final i = field.order[draw];
      final k = i * 4;
      final out = draw * 4;
      final near = ((field.projected[k + 2] + 1) * 0.5).clamp(0.0, 1.0);
      final grain =
          baseGrain * field.seeds[k + 3] * (0.34 + near * near * 1.70);
      final spriteScale = grain / 15;
      field.transforms[out] = spriteScale;
      field.transforms[out + 1] = 0;
      field.transforms[out + 2] = field.projected[k] - 16 * spriteScale;
      field.transforms[out + 3] = field.projected[k + 1] - 16 * spriteScale;
      final depth = (near * 31).round().clamp(0, 31);
      final light = (field.projected[k + 3] * 7).round().clamp(0, 7);
      field.colors[draw] = field.palette[depth * 8 + light];
    }
    canvas.drawRawAtlas(
      sprite,
      field.transforms,
      field.rects,
      field.colors,
      BlendMode.modulate,
      null,
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DropletPainter old) =>
      old.state != state ||
      old.theme != theme ||
      old.breathing != breathing ||
      old.measured != measured ||
      old.field != field ||
      old.sprite != sprite;
}
