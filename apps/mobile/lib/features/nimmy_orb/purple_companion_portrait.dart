import 'package:flutter/material.dart';

import '../../models/nimmy_state.dart';
import 'hydro_droplet_orb.dart';

/// A render of the bundled GLB, used where a persistent 3D engine is unnecessary.
class PurpleCompanionPortrait extends StatefulWidget {
  const PurpleCompanionPortrait({
    super.key,
    this.size = 180,
    this.state = NimmyOrbState.idle,
    this.onTap,
    this.audioLevel,
    this.motionEnabled = true,
    this.animationSpeed = 1,
    this.powerSave = false,
  });

  static const asset = 'assets/companion/nimmy-purple-ai-avatar.webp';
  final double size;
  final NimmyOrbState state;
  final VoidCallback? onTap;
  final double? audioLevel;
  final bool motionEnabled;
  final double animationSpeed;
  final bool powerSave;

  @override
  State<PurpleCompanionPortrait> createState() =>
      _PurpleCompanionPortraitState();
}

class _PurpleCompanionPortraitState extends State<PurpleCompanionPortrait>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _breath;
  bool _foreground = true;
  bool _motionAllowed = false;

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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant PurpleCompanionPortrait oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncMotion();
  }

  void _syncMotion() {
    _motionAllowed =
        _foreground &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        widget.motionEnabled &&
        !widget.powerSave;
    _breath.duration = Duration(
      milliseconds: (2200 / widget.animationSpeed.clamp(0.5, 1.8)).round(),
    );
    if (_motionAllowed) {
      if (!_breath.isAnimating) _breath.repeat(reverse: true);
    } else {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final measured = widget.audioLevel;
    final level = measured != null && measured.isFinite
        ? measured.clamp(0.0, 1.0)
        : 0.0;
    final color = switch (widget.state) {
      NimmyOrbState.error => const Color(0xFFB45345),
      NimmyOrbState.success => const Color(0xFF4F8A66),
      NimmyOrbState.listening ||
      NimmyOrbState.recording => const Color(0xFF8B5CF6),
      _ => const Color(0xFFA78BFA),
    };
    return Semantics(
      button: widget.onTap != null,
      label: 'Nimmy companion: ${nimmyOrbStatusLabel(widget.state)}',
      child: GestureDetector(
        onTap: widget.onTap,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _breath,
            builder: (context, child) {
              final phase = _motionAllowed
                  ? Curves.easeInOut.transform(_breath.value)
                  : 0.0;
              return SizedBox.square(
                dimension: widget.size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: widget.size * 0.65,
                      height: widget.size * 0.65,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: color.withValues(alpha: 0.12 + level * 0.1),
                            blurRadius: widget.size * 0.14,
                            spreadRadius: widget.size * 0.025,
                          ),
                        ],
                      ),
                    ),
                    Transform.translate(
                      offset: Offset(0, -widget.size * 0.018 * phase),
                      child: Transform.scale(
                        scale: 1 + phase * 0.012,
                        child: child,
                      ),
                    ),
                  ],
                ),
              );
            },
            child: Image.asset(
              PurpleCompanionPortrait.asset,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => Icon(
                Icons.auto_awesome,
                size: widget.size * 0.5,
                color: const Color(0xFF8B5CF6),
                semanticLabel: 'Companion preview unavailable',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
