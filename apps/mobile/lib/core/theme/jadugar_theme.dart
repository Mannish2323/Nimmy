import 'package:flutter/material.dart';

/// 🪄 JADUGAR NIMMY AI — Magical Design System
///
/// New magical theme layered on top of existing Nimmy architecture.
/// All existing NimmyColors/ThemeData preserved intact.
/// New magical colors, mascot assets, folded-paper cards, and animations.

abstract final class JadugarColors {
  // Magical Brand Palette
  static const Color magicalPurple = Color(0xFF7950D8);
  static const Color lavender = Color(0xFFBBA5F5);
  static const Color softPink = Color(0xFFF7D8EA);
  static const Color creamPaper = Color(0xFFFFF4E5);
  static const Color midnightPurple = Color(0xFF24163F);
  static const Color goldenAccent = Color(0xFFFFD66B);
  static const Color softWhite = Color(0xFFFFFCFF);

  // Surface tones for folded paper
  static const Color paperShadow = Color(0x33000000);
  static const Color paperHighlight = Color(0x80FFFFFF);
  static const Color paperFold = Color(0x22FFFFFF);
  static const Color paperCrease = Color(0x11000000);

  // Glow effects
  static const Color purpleGlow = Color(0x667950D8);
  static const Color goldGlow = Color(0x66FFD66B);
  static const Color lavenderGlow = Color(0x44BBA5F5);

  // Text on cream paper
  static const Color parchmentInk = Color(0xFF3A1A5E);
  static const Color parchmentMuted = Color(0xFF5E4A7E);

  // Navigation badge
  static const Color orbMagical = Color(0xFF7950D8);
}

abstract final class JadugarSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double hero = 48;
  static const double fold = 12;
}

abstract final class JadugarRadius {
  static const double sm = 12;
  static const double md = 18;
  static const double lg = 26;
  static const double xl = 32;
  static const double hero = 40;
  static const double pill = 999;
  static const double paperCorner = 16;
}

abstract final class JadugarDurations {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration medium = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 400);
  static const Duration pageTurn = Duration(milliseconds: 550);
  static const Duration pulse = Duration(milliseconds: 2000);
}

abstract final class JadugarAnimations {
  static const Curve unfold = Curves.easeOutCubic;
  static const Curve sparkle = Curves.elasticOut;
  static const Curve paperTurn = Curves.easeInOutCubic;
  static const Curve pulseGentle = Curves.easeInOutSine;
}

/// Mascot expression states
enum JadugarMascotExpression {
  happy,
  thinking,
  working,
  excited,
  sleeping,
  confused,
  magicalSuccess,
}

/// Mascot body poses
enum JadugarMascotPose {
  standing,
  waving,
  holdingWand,
  reading,
  sleepingOnBook,
  spellcasting,
}

/// Brand typography presets
abstract class JadugarTypography {
  static const TextStyle brandLarge = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.8,
    height: 1.1,
    color: JadugarColors.midnightPurple,
  );

  static const TextStyle brandMedium = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    height: 1.15,
    color: JadugarColors.midnightPurple,
  );

  static const TextStyle brandSmall = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    height: 1.3,
    color: JadugarColors.midnightPurple,
  );

  static const TextStyle spellText = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    height: 1.5,
    color: JadugarColors.parchmentInk,
  );

  static const TextStyle incantation = TextStyle(
    fontSize: 14,
    fontStyle: FontStyle.italic,
    color: JadugarColors.parchmentMuted,
  );
}

/// 3D folded paper shadow helper
BoxShadow foldShadow({
  Color color = JadugarColors.paperShadow,
  double blurRadius = 14,
  Offset offset = const Offset(0, 8),
  double spreadRadius = -2,
}) {
  return BoxShadow(
    color: color,
    blurRadius: blurRadius,
    offset: offset,
    spreadRadius: spreadRadius,
  );
}

/// Soft outer glow box decoration
BoxDecoration glowBox({
  required Color glowColor,
  required double radius,
  Color? surfaceColor,
  BorderRadius? borderRadius,
  Border? border,
}) {
  return BoxDecoration(
    color: surfaceColor,
    borderRadius: borderRadius ?? BorderRadius.circular(JadugarRadius.lg),
    border: border,
    boxShadow: [
      BoxShadow(
        color: glowColor.withValues(alpha: 0.25),
        blurRadius: radius,
        spreadRadius: -radius / 4,
      ),
    ],
  );
}

/// Paper corner fold clip path helper
class PaperCornerClip extends CustomClipper<RRect> {
  final bool topLeft;
  final bool topRight;
  final bool bottomLeft;
  final bool bottomRight;

  PaperCornerClip({
    this.topLeft = true,
    this.topRight = true,
    this.bottomLeft = false,
    this.bottomRight = false,
  });

  @override
  RRect getClip(Size size) {
    final radius = const Radius.circular(JadugarRadius.paperCorner);
    return RRect.fromRectAndCorners(
      Rect.fromLTWH(0, 0, size.width, size.height),
      topLeft: topLeft ? radius : Radius.zero,
      topRight: topRight ? radius : Radius.zero,
      bottomLeft: bottomLeft ? radius : Radius.zero,
      bottomRight: bottomRight ? radius : Radius.zero,
    );
  }

  @override
  bool shouldReclip(covariant PaperCornerClip old) =>
      old.topLeft != topLeft ||
      old.topRight != topRight ||
      old.bottomLeft != bottomLeft ||
      old.bottomRight != bottomRight;
}

/// Animated sparkle particle
class SparkleParticle extends StatefulWidget {
  final Offset position;
  final Color color;
  final double size;
  final Duration duration;

  const SparkleParticle({
    super.key,
    required this.position,
    this.color = JadugarColors.goldenAccent,
    this.size = 8.0,
    this.duration = JadugarDurations.slow,
  });

  @override
  State<SparkleParticle> createState() => _SparkleParticleState();
}

class _SparkleParticleState extends State<SparkleParticle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.5, end: 1.2).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _opacity = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Positioned(
          left: widget.position.dx,
          top: widget.position.dy,
          child: Opacity(
            opacity: _opacity.value,
            child: Transform.scale(
              scale: _scale.value,
              child: child,
            ),
          ),
        );
      },
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withValues(alpha: 0.6),
              blurRadius: 6,
              spreadRadius: 1,
            ),
          ],
        ),
      ),
    );
  }
}

/// Floating magical stars background
class MagicalStarsBackground extends StatelessWidget {
  final int starCount;

  const MagicalStarsBackground({super.key, this.starCount = 12});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: List.generate(starCount, (index) {
        final angle = (index * 0.618034) % (3.14159 * 2);
        final distance = 40.0 + (index * 15.0);
        return Positioned(
          left: -distance + (index % 2 == 0 ? distance * 0.5 : distance * 1.5),
          top: -distance + ((index * 0.381966) % distance),
          child: Transform.rotate(
            angle: angle,
            child: const Icon(
              Icons.star_rounded,
              color: JadugarColors.goldenAccent,
              size: 16,
            ),
          ),
        );
      }),
    );
  }
}

/// Wand glow effect
class WandGlow extends StatefulWidget {
  final bool active;
  final Color glowColor;

  const WandGlow({super.key, this.active = false, this.glowColor = JadugarColors.purpleGlow});

  @override
  State<WandGlow> createState() => _WandGlowState();
}

class _WandGlowState extends State<WandGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: JadugarDurations.pulse,
    );
    _pulse = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );
    if (widget.active) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant WandGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _controller.repeat(reverse: true);
    } else if (!widget.active && oldWidget.active) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        return Opacity(
          opacity: widget.active ? _pulse.value : 0.0,
          child: child,
        );
      },
      child: Container(
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              widget.glowColor.withValues(alpha: 0.0),
              widget.glowColor.withValues(alpha: 0.4),
              widget.glowColor.withValues(alpha: 0.8),
            ],
            stops: const [0.5, 0.8, 1.0],
          ),
        ),
      ),
    );
  }
}

/// Nimmy Mascot Widget — Animated chibi wizard
class NimmyMascot extends StatefulWidget {
  final JadugarMascotExpression expression;
  final JadugarMascotPose pose;
  final double size;
  final bool animating;
  final VoidCallback? onTap;

  const NimmyMascot({
    super.key,
    this.expression = JadugarMascotExpression.happy,
    this.pose = JadugarMascotPose.holdingWand,
    this.size = 120.0,
    this.animating = false,
    this.onTap,
  });

  @override
  State<NimmyMascot> createState() => _NimmyMascotState();
}

class _NimmyMascotState extends State<NimmyMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animationController;
  late final Animation<double> _bounce;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: JadugarDurations.pulse,
    );
    _bounce = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOutSine),
    );
    if (widget.animating) _animationController.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant NimmyMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animating && !oldWidget.animating) {
      _animationController.repeat(reverse: true);
    } else if (!widget.animating && oldWidget.animating) {
      _animationController.stop();
      _animationController.reset();
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  IconData _expressionIcon() {
    switch (widget.expression) {
      case JadugarMascotExpression.happy:
        return Icons.sentiment_very_satisfied_rounded;
      case JadugarMascotExpression.thinking:
        return Icons.psychology_rounded;
      case JadugarMascotExpression.working:
        return Icons.build_circle_rounded;
      case JadugarMascotExpression.excited:
        return Icons.star_rounded;
      case JadugarMascotExpression.sleeping:
        return Icons.nightlight_rounded;
      case JadugarMascotExpression.confused:
        return Icons.help_outline_rounded;
      case JadugarMascotExpression.magicalSuccess:
        return Icons.emoji_events_rounded;
    }
  }

  Color _expressionColor() {
    switch (widget.expression) {
      case JadugarMascotExpression.happy:
        return JadugarColors.goldenAccent;
      case JadugarMascotExpression.thinking:
        return JadugarColors.lavender;
      case JadugarMascotExpression.working:
        return JadugarColors.purpleGlow;
      case JadugarMascotExpression.excited:
        return JadugarColors.goldenAccent;
      case JadugarMascotExpression.sleeping:
        return JadugarColors.midnightPurple;
      case JadugarMascotExpression.confused:
        return JadugarColors.softPink;
      case JadugarMascotExpression.magicalSuccess:
        return JadugarColors.goldenAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _bounce,
      builder: (context, child) {
        return GestureDetector(
          onTap: widget.onTap,
          child: Transform.scale(
            scale: widget.animating ? _bounce.value : 1.0,
            child: Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: JadugarColors.paperShadow,
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Wizard hat shadow
                  Container(
                    margin: const EdgeInsets.only(top: widget.size * 0.18),
                    width: widget.size * 0.75,
                    height: widget.size * 0.45,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                  ),
                  // Wizard hat
                  Container(
                    margin: const EdgeInsets.only(top: widget.size * 0.12),
                    width: widget.size * 0.7,
                    height: widget.size * 0.55,
                    decoration: BoxDecoration(
                      color: JadugarColors.midnightPurple,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(widget.size * 0.12),
                        topRight: Radius.circular(widget.size * 0.12),
                        bottomLeft: Radius.circular(widget.size * 0.08),
                        bottomRight: Radius.circular(widget.size * 0.08),
                      ),
                      border: Border.all(
                        color: JadugarColors.goldenAccent,
                        width: 3,
                      ),
                    ),
                    child: Container(
                      margin: EdgeInsets.only(
                        top: widget.size * 0.08,
                        left: widget.size * 0.18,
                      ),
                      child: const Icon(
                        Icons.star_rounded,
                        color: JadugarColors.goldenAccent,
                        size: 20,
                      ),
                    ),
                  ),
                  // Face circle
                  Container(
                    width: widget.size * 0.52,
                    height: widget.size * 0.52,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5E6D3),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: JadugarColors.midnightPurple.withValues(alpha: 0.3),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Eyes
                                        Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _eye(left: true),
                                SizedBox(width: widget.size * 0.06),
                                _eye(left: false),
                              ],
                            ),
                        // Smile
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          child: CustomPaint(
                            size: Size(widget.size * 0.2, widget.size * 0.12),
                            painter: SmilePainter(color: Colors.purple.shade700),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Purple robe collar
                  Container(
                    margin: const EdgeInsets.only(top: widget.size * 0.55),
                    width: widget.size * 0.85,
                    height: widget.size * 0.25,
                    decoration: BoxDecoration(
                      color: JadugarColors.magicalPurple,
                      borderRadius: BorderRadius.circular(widget.size * 0.15),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        Icons.star_rounded,
                        color: JadugarColors.goldenAccent.withValues(alpha: 0.8),
                        size: widget.size * 0.08,
                      ),
                    ),
                  ),
                  // Expression indicator
                  Positioned(
                    top: widget.size * 0.02,
                    right: widget.size * 0.02,
                    child: Container(
                      width: widget.size * 0.14,
                      height: widget.size * 0.14,
                      decoration: BoxDecoration(
                        color: _expressionColor(),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: _expressionColor().withValues(alpha: 0.6),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Icon(
                        _expressionIcon(),
                        color: JadugarColors.midnightPurple,
                        size: widget.size * 0.07,
                      ),
                    ),
                  ),
                  // Magical sparkles around
                  if (widget.expression == JadugarMascotExpression.magicalSuccess ||
                      widget.expression == JadugarMascotExpression.excited)
                    ...[
                      SparkleParticle(
                        position: Offset(-widget.size * 0.35, -widget.size * 0.3),
                        color: JadugarColors.goldenAccent,
                        size: widget.size * 0.08,
                      ),
                      SparkleParticle(
                        position: Offset(widget.size * 0.25, -widget.size * 0.2),
                        color: JadugarColors.lavender,
                        size: widget.size * 0.06,
                      ),
                    ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _eye({required bool left}) {
    return Container(
      width: widget.size * 0.12,
      height: widget.size * 0.12,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.black.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: Center(
        child: Container(
          width: widget.size * 0.05,
          height: widget.size * 0.05,
          decoration: BoxDecoration(
            color: Colors.black,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// Smile painter for mascot
class SmilePainter extends CustomPainter {
  final Color color;
  SmilePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromLTWH(
      size.width * 0.25,
      size.height * 0.35,
      size.width * 0.5,
      size.height * 0.5,
    );
    canvas.drawArc(rect, 0.4, 2.4, false, paint);
  }

  @override
  bool shouldRepaint(covariant SmilePainter old) => old.color != color;
}

/// Magical folded paper card — core UI component
class FoldedPaperCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color surfaceColor;
  final Border? border;
  final bool elevated;
  final bool isFlipping;
  final VoidCallback? onTap;

  const FoldedPaperCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.surfaceColor = JadugarColors.creamPaper,
    this.border,
    this.elevated = true,
    this.isFlipping = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(JadugarRadius.paperCorner),
        border: border,
        boxShadow: elevated
            ? [
                foldShadow(),
                BoxShadow(
                  color: JadugarColors.paperHighlight.withValues(alpha: 0.4),
                  blurRadius: 0,
                  offset: const Offset(0, -2),
                  spreadRadius: 0,
                ),
              ]
            : [],
      ),
      child: child,
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(JadugarRadius.paperCorner),
        child: card,
      );
    }

    return card;
  }
}

/// Magical button with glowing effect
class MagicalButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool isLoading;
  final bool isPrimary;
  final Color? glowColor;
  final double width;

  const MagicalButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.isLoading = false,
    this.isPrimary = true,
    this.glowColor,
    this.width = double.infinity,
  });

  @override
  State<MagicalButton> createState() => _MagicalButtonState();
}

class _MagicalButtonState extends State<MagicalButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: JadugarDurations.fast,
    );
    _scale = Tween<double>(begin: 1.0, end: 0.95).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  void _onTapDown(TapDownDetails details) {
    _controller.forward();
  }

  void _onTapUp(TapUpDetails details) {
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final glow = widget.glowColor ?? (widget.isPrimary ? JadugarColors.magicalPurple : JadugarColors.goldenAccent);

    return GestureDetector(
      onTapDown: widget.isLoading ? null : _onTapDown,
      onTapUp: widget.isLoading ? null : _onTapUp,
      onTap: widget.isLoading ? null : widget.onPressed,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) {
          return Transform.scale(
            scale: _scale.value,
            child: Container(
              width: widget.width,
              height: 56,
              decoration: BoxDecoration(
                gradient: widget.isPrimary
                    ? LinearGradient(
                        colors: [
                          JadugarColors.magicalPurple,
                          JadugarColors.midnightPurple,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: widget.isPrimary ? null : Colors.transparent,
                borderRadius: BorderRadius.circular(JadugarRadius.pill),
                border: widget.isPrimary
                    ? null
                    : Border.all(
                        color: JadugarColors.magicalPurple,
                        width: 2,
                      ),
                boxShadow: widget.isLoading
                    ? []
                    : [
                        BoxShadow(
                          color: glow.withValues(alpha: 0.35),
                          blurRadius: 12,
                          spreadRadius: -2,
                          offset: const Offset(0, 4),
                        ),
                      ],
              ),
              alignment: Alignment.center,
              child: widget.isLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(JadugarColors.goldenAccent),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.icon != null) ...[
                          Icon(
                            widget.icon,
                            color: JadugarColors.softWhite,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          widget.label,
                          style: const TextStyle(
                            color: JadugarColors.softWhite,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Magical loading animation
class MagicalLoadingAnimation extends StatefulWidget {
  final String message;
  final Color primaryColor;

  const MagicalLoadingAnimation({
    super.key,
    this.message = 'Nimmy is weaving magic...',
    this.primaryColor = JadugarColors.magicalPurple,
  });

  @override
  State<MagicalLoadingAnimation> createState() => _MagicalLoadingAnimationState();
}

class _MagicalLoadingAnimationState extends State<MagicalLoadingAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _rotation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _rotation = Tween<double>(begin: 0, end: 6.28318).animate(
      CurvedAnimation(parent: _controller, curve: Curves.linear),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _rotation,
          builder: (context, child) {
            return Transform.rotate(
              angle: _rotation.value,
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: widget.primaryColor.withValues(alpha: 0.3),
                    width: 3,
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: widget.primaryColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          widget.message,
          style: const TextStyle(
            color: JadugarColors.midnightPurple,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontStyle: FontStyle.italic,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          '✨ Sparkles are flying...',
          style: TextStyle(
            color: JadugarColors.parchmentMuted,
            fontSize: 12,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
  }
}

/// Voice-reactive orb — replaces the simple orb with magical Nimmy
class MagicalVoiceOrb extends StatefulWidget {
  final NimmyOrbState state;
  final double size;
  final VoidCallback? onTap;
  final double audioLevel;

  const MagicalVoiceOrb({
    super.key,
    required this.state,
    this.size = 200,
    this.onTap,
    this.audioLevel = 0.3,
  });

  @override
  State<MagicalVoiceOrb> createState() => _MagicalVoiceOrbState();
}

class _MagicalVoiceOrbState extends State<MagicalVoiceOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulse;
  late final AnimationController _spinController;
  late final Animation<double> _spin;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    _pulse = Tween<double>(begin: 0.9, end: 1.1).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOutSine),
    );
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _spin = Tween<double>(begin: 0, end: 6.28318).animate(
      CurvedAnimation(parent: _spinController, curve: Curves.linear),
    );

    _updateAnimation(widget.state);
  }

  @override
  void didUpdateWidget(covariant MagicalVoiceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _updateAnimation(widget.state);
    }
  }

  void _updateAnimation(NimmyOrbState state) {
    switch (state) {
      case NimmyOrbState.idle:
      case NimmyOrbState.success:
      case NimmyOrbState.error:
        _pulseController.stop();
        _spinController.stop();
        break;
      case NimmyOrbState.listening:
      case NimmyOrbState.wakeDetected:
        _pulseController.repeat(reverse: true);
        break;
      case NimmyOrbState.transcribing:
      case NimmyOrbState.thinking:
      case NimmyOrbState.confirmation:
      case NimmyOrbState.executing:
        _pulseController.stop();
        _spinController.repeat();
        break;
      case NimmyOrbState.speaking:
        _pulseController.repeat(reverse: true);
        _spinController.repeat();
        break;
      case NimmyOrbState.cancelled:
      case NimmyOrbState.offline:
        _pulseController.stop();
        _spinController.stop();
        break;
    }
  }

  Color _stateColor() {
    switch (widget.state) {
      case NimmyOrbState.idle:
        return JadugarColors.midnightPurple;
      case NimmyOrbState.listening:
        return JadugarColors.magicalPurple;
      case NimmyOrbState.wakeDetected:
        return JadugarColors.goldenAccent;
      case NimmyOrbState.transcribing:
      case NimmyOrbState.thinking:
      case NimmyOrbState.confirmation:
      case NimmyOrbState.executing:
        return JadugarColors.lavender;
      case NimmyOrbState.speaking:
        return JadugarColors.softPink;
      case NimmyOrbState.success:
        return JadugarColors.goldenAccent;
      case NimmyOrbState.error:
        return Colors.redAccent;
      case NimmyOrbState.cancelled:
        return JadugarColors.midnightPurple;
      case NimmyOrbState.offline:
        return Colors.grey;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _stateColor();

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulse, _spin]),
        builder: (context, child) {
          return Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: 0.1),
                  color.withValues(alpha: 0.4),
                  color.withValues(alpha: 0.8),
                ],
                stops: const [0.4, 0.7, 1.0],
              ),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.35),
                  blurRadius: widget.state == NimmyOrbState.listening ||
                          widget.state == NimmyOrbState.speaking
                      ? 30
                      : 15,
                  spreadRadius: widget.state == NimmyOrbState.listening ||
                          widget.state == NimmyOrbState.speaking
                      ? 4
                      : 0,
                ),
              ],
            ),
            child: Transform.rotate(
              angle: widget.state == NimmyOrbState.speaking ||
                      widget.state == NimmyOrbState.thinking
                  ? _spin.value
                  : 0,
              child: Center(
                child: Container(
                  width: widget.size * 0.5,
                  height: widget.size * 0.5,
                  decoration: BoxDecoration(
                    color: JadugarColors.creamPaper,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    _stateIcon(),
                    color: color,
                    size: widget.size * 0.22,
                  ),
                ),
              ),
            ),
          ),
        },
      ),
    );
  }

  IconData _stateIcon() {
    switch (widget.state) {
      case NimmyOrbState.idle:
        return Icons.circle;
      case NimmyOrbState.listening:
      case NimmyOrbState.wakeDetected:
        return Icons.mic_rounded;
      case NimmyOrbState.transcribing:
        return Icons.transcribe_rounded;
      case NimmyOrbState.thinking:
        return Icons.psychology_rounded;
      case NimmyOrbState.confirmation:
        return Icons.check_circle_outline_rounded;
      case NimmyOrbState.executing:
        return Icons.build_rounded;
      case NimmyOrbState.speaking:
        return Icons.chat_bubble_rounded;
      case NimmyOrbState.success:
        return Icons.emoji_events_rounded;
      case NimmyOrbState.error:
        return Icons.error_outline_rounded;
      case NimmyOrbState.cancelled:
        return Icons.cancel_outlined;
      case NimmyOrbState.offline:
        return Icons.wifi_off_rounded;
    }
  }
}

/// Magical status badge
class MagicalStatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const MagicalStatusBadge({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(JadugarRadius.pill),
        border: Border.all(
          color: color.withValues(alpha: 0.5),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.2),
            blurRadius: 8,
            spreadRadius: -2,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: JadugarColors.midnightPurple,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// 🪄 JADUGAR THEME — Magical theme overlay for existing Nimmy architecture
///
/// Builds on top of existing NimmyTheme.darkTheme without replacing it.
/// All existing NimmyColors preserved. New magical colors applied as overlays.

class JadugarTheme {
  /// Returns a magical theme based on the existing Nimmy dark theme
  /// with magical brand colors applied.
  static ThemeData get magicalTheme {
    return NimmyTheme.darkTheme.copyWith(
      scaffoldBackgroundColor: JadugarColors.midnightPurple,
      scaffoldBackgroundImage: const DecorationImage(
        image: AssetImage('packages/jadugar_assets/images/magical_background.png'),
        fit: BoxFit.cover,
      ),
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: JadugarColors.softWhite,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: JadugarColors.creamPaper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JadugarRadius.paperCorner),
          side: const BorderSide(
            color: JadugarColors.magicalPurple,
            width: 1.5,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 56),
          padding: const EdgeInsets.symmetric(
            horizontal: JadugarSpacing.lg,
            vertical: JadugarSpacing.md,
          ),
          backgroundColor: JadugarColors.magicalPurple,
          foregroundColor: JadugarColors.softWhite,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(JadugarRadius.pill),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
          elevation: 4,
          shadowColor: JadugarColors.purpleGlow,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 56),
          foregroundColor: JadugarColors.magicalPurple,
          side: const BorderSide(
            color: JadugarColors.magicalPurple,
            width: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(JadugarRadius.pill),
          ),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: JadugarColors.creamPaper,
        modalBackgroundColor: JadugarColors.creamPaper,
        showDragHandle: true,
        dragHandleColor: JadugarColors.goldenAccent,
        backgroundFilterColor: Colors.black45,
      ),
      textTheme: NimmyTheme.darkTheme.textTheme.copyWith(
        displayLarge: const TextStyle(
          fontSize: 36,
          height: 1.05,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.2,
          color: JadugarColors.midnightPurple,
        ),
        headlineLarge: JadugarTypography.brandLarge,
        headlineMedium: JadugarTypography.brandMedium,
        titleLarge: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: JadugarColors.midnightPurple,
        ),
        titleMedium: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: JadugarColors.midnightPurple,
        ),
        bodyLarge: const TextStyle(
          fontSize: 16,
          height: 1.45,
          color: JadugarColors.parchmentInk,
        ),
        bodyMedium: const TextStyle(
          fontSize: 14,
          height: 1.45,
          color: JadugarColors.parchmentMuted,
        ),
        bodySmall: const TextStyle(
          fontSize: 12,
          height: 1.35,
          color: JadugarColors.parchmentMuted,
        ),
        labelLarge: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: JadugarColors.midnightPurple,
        ),
      ),
    );
  }
}

/// Paper unfolding page transition
class PageUnfoldTransition extends StatelessWidget {
  final Widget child;
  final Animation<double> animation;

  const PageUnfoldTransition({
    super.key,
    required this.child,
    required this.animation,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        return Transform(
          alignment: Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 0, 0.003)
            ..rotateY((1.0 - animation.value) * 1.5708),
          child: Opacity(
            opacity: animation.value,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}