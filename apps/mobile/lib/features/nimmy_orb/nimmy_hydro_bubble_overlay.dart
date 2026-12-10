import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../core/theme/jadugar_theme.dart';
import '../../models/companion_config.dart';
import '../../models/reminder.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_service.dart';
import '../../widgets/confirmation_sheet.dart';
import 'hydro_bubble_physics.dart';
import 'nimmy_orb_widget.dart';

/// Floating draggable Hydro AI Assistant Bubble with bottom Drag-to-Bin
/// particle shatter/dissolve and a real command/chat assistant panel.
class NimmyHydroBubbleOverlay extends StatefulWidget {
  const NimmyHydroBubbleOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<NimmyHydroBubbleOverlay> createState() =>
      _NimmyHydroBubbleOverlayState();
}

class _NimmyHydroBubbleOverlayState extends State<NimmyHydroBubbleOverlay>
    with TickerProviderStateMixin {
  static const double _bubbleSize = 74;
  static const double _binSize = 68;
  static const double _binExtraBottomOffset = 18;
  static const double _binCaptureRadius = 76;

  Offset? _position;
  bool _isDragging = false;
  bool _inBinZone = false;
  double _binScale = 1.0;
  bool _isDismissed = false;

  late final AnimationController _snapController;
  Animation<Offset>? _snapAnimation;

  Ticker? _shatterTicker;
  List<HydroShatterParticle> _shatterParticles = const [];
  Duration? _lastTickElapsed;

  @override
  void initState() {
    super.initState();
    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..addListener(() {
        final anim = _snapAnimation;
        if (anim != null && mounted) {
          setState(() => _position = anim.value);
        }
      });
  }

  @override
  void dispose() {
    _snapController.dispose();
    _shatterTicker?.dispose();
    super.dispose();
  }

  HydroViewportBounds _boundsFor(BuildContext context, BoxConstraints box) {
    final padding = MediaQuery.paddingOf(context);
    return HydroViewportBounds(
      size: Size(box.maxWidth, box.maxHeight),
      margin: 16,
      topInset: padding.top + 14,
      bottomInset: padding.bottom + 94,
    );
  }

  Offset _ensureInitialPosition(HydroViewportBounds bounds) {
    final existing = _position;
    if (existing != null) {
      return clampHydroBubblePosition(existing, _bubbleSize, bounds);
    }
    return clampHydroBubblePosition(
      Offset(
        bounds.size.width - _bubbleSize - bounds.margin,
        bounds.size.height - _bubbleSize - bounds.bottomInset - 12,
      ),
      _bubbleSize,
      bounds,
    );
  }

  void _startShatterBurst(Offset origin, NimmyOrbState orbState) {
    final primary = switch (orbState) {
      NimmyOrbState.listening => const Color(0xFF06B6D4),
      NimmyOrbState.thinking => const Color(0xFF8B5CF6),
      NimmyOrbState.speaking || NimmyOrbState.success => const Color(0xFF10B981),
      NimmyOrbState.error => const Color(0xFFF43F5E),
      _ => const Color(0xFF38BDF8),
    };
    const accent = Color(0xFFFBBF24);

    _shatterParticles = spawnHydroShatterParticles(
      origin: origin,
      primaryColor: primary,
      accentColor: accent,
      count: 38,
    );
    _lastTickElapsed = null;
    _shatterTicker?.dispose();
    _shatterTicker = createTicker((elapsed) {
      final prev = _lastTickElapsed;
      _lastTickElapsed = elapsed;
      if (prev == null) return;
      final dt = (elapsed - prev).inMicroseconds / 1000000.0;
      final next = stepHydroShatterParticles(_shatterParticles, dt);
      if (!mounted) return;
      setState(() => _shatterParticles = next);
      if (next.isEmpty) {
        _shatterTicker?.stop();
      }
    })
      ..start();
  }

  void _dismissToBin(Offset dropOrigin, NimmyOrbState orbState) {
    HapticFeedback.heavyImpact();
    _startShatterBurst(dropOrigin, orbState);
    setState(() {
      _isDragging = false;
      _inBinZone = false;
      _binScale = 1.0;
      _isDismissed = true;
    });
  }

  void _restoreBubble(HydroViewportBounds bounds) {
    HapticFeedback.selectionClick();
    setState(() {
      _isDismissed = false;
      _position = clampHydroBubblePosition(
        Offset(
          bounds.size.width - _bubbleSize - bounds.margin,
          bounds.size.height - _bubbleSize - bounds.bottomInset - 12,
        ),
        _bubbleSize,
        bounds,
      );
    });
  }

  void _openAssistantSheet(
    BuildContext context,
    Offset bubbleCenter,
    HydroViewportBounds bounds,
  ) {
    HapticFeedback.lightImpact();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _HydroQuickAssistantSheet(
                        onDismissToBin: () {
                          Navigator.of(sheetCtx).pop();
                          final orbState = context.read<NimmyController>().orbState;
                          _dismissToBin(bubbleCenter, orbState);
                        },
                        onOpenVoiceCenter: () {
                          Navigator.of(sheetCtx).pop();
                          context.push('/voice');
                        },
                        onOpenStudio: () {
                          Navigator.of(sheetCtx).pop();
                          context.push('/bubble-studio');
                        },
      ),
    );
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
    final controller = context.watch<NimmyController>();
    final companionConfig =
        _maybeSettings(context)?.config ?? const NimmyCompanionConfig();
    final bubbleSize = companionConfig.bubbleSize;
    final orbState = controller.orbState;

    if (!companionConfig.floatingBubbleEnabled) {
      return widget.child;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = _boundsFor(context, constraints);
        final pos = _ensureInitialPosition(bounds);
        final binCenter = computeHydroBinCenter(
          bounds,
          binSize: _binSize,
          extraBottomOffset: _binExtraBottomOffset,
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,

            // Particle shatter burst layer
            if (_shatterParticles.isNotEmpty)
              IgnorePointer(
                child: CustomPaint(
                  painter: _HydroShatterPainter(particles: _shatterParticles),
                ),
              ),

            // Restore pill when dismissed into bin
            if (_isDismissed)
              Positioned(
                right: bounds.margin,
                bottom: bounds.bottomInset + 6,
                child: Semantics(
                  button: true,
                  label: 'Restore Nimmy Hydro Bubble',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _restoreBubble(bounds),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: JadugarColors.midnightPurple.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.55),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF38BDF8).withValues(alpha: 0.25),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.water_drop_rounded,
                              size: 16,
                              color: Color(0xFF38BDF8),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Restore Bubble',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Bottom Drag-to-Bin dismiss target
            if (!_isDismissed && _isDragging)
              Positioned(
                key: const Key('hydro_delete_bin'),
                left: binCenter.dx - _binSize / 2,
                top: binCenter.dy - _binSize / 2,
                child: IgnorePointer(
                  child: AnimatedScale(
                    scale: _binScale,
                    duration: const Duration(milliseconds: 140),
                    child: Container(
                      width: _binSize,
                      height: _binSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _inBinZone
                            ? const Color(0xFFF43F5E).withValues(alpha: 0.34)
                            : JadugarColors.midnightPurple.withValues(alpha: 0.88),
                        border: Border.all(
                          color: _inBinZone
                              ? const Color(0xFFF43F5E)
                              : Colors.white.withValues(alpha: 0.35),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: (_inBinZone
                                    ? const Color(0xFFF43F5E)
                                    : const Color(0xFF38BDF8))
                                .withValues(alpha: _inBinZone ? 0.55 : 0.22),
                            blurRadius: _inBinZone ? 26 : 14,
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            color: _inBinZone
                                ? const Color(0xFFFFE4E6)
                                : Colors.white70,
                            size: 24,
                          ),
                          Text(
                            _inBinZone ? 'DROP' : 'BIN',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: _inBinZone
                                  ? const Color(0xFFFFE4E6)
                                  : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // Draggable Floating Hydro AI Assistant Bubble
            if (!_isDismissed)
              Positioned(
                // Keep the active drag recognizer when the sibling bin appears.
                key: const Key('hydro_assistant_position'),
                left: pos.dx,
                top: pos.dy,
                child: Semantics(
                  button: true,
                  label: 'Nimmy Hydro AI Assistant Bubble',
                  hint: 'Tap to open assistant or drag to bottom bin to dismiss',
                  child: GestureDetector(
                    key: const Key('hydro_assistant_bubble'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openAssistantSheet(
                      context,
                      pos + const Offset(_bubbleSize / 2, _bubbleSize / 2),
                      bounds,
                    ),
                    onDoubleTap: () {
                      HapticFeedback.selectionClick();
                      context.push('/voice');
                    },
                    onLongPress: () {
                      HapticFeedback.mediumImpact();
                      context.push('/bubble-studio');
                    },
                    onPanStart: (_) {
                      _snapController.stop();
                      setState(() {
                        _isDragging = true;
                        _position = pos;
                      });
                    },
                    onPanUpdate: (details) {
                      final updated = clampHydroBubblePosition(
                        (_position ?? pos) + details.delta,
                        _bubbleSize,
                        bounds,
                      );
                      final proximity = computeHydroBinProximity(
                        bubbleTopLeft: updated,
                        bubbleSize: _bubbleSize,
                        binCenter: binCenter,
                        captureRadius: _binCaptureRadius,
                      );
                      if (proximity.inCaptureZone && !_inBinZone) {
                        HapticFeedback.selectionClick();
                      }
                      setState(() {
                        _position = updated;
                        _inBinZone = proximity.inCaptureZone;
                        _binScale = proximity.binScale;
                      });
                    },
                    onPanEnd: (_) {
                      final current = _position ?? pos;
                      final proximity = computeHydroBinProximity(
                        bubbleTopLeft: current,
                        bubbleSize: _bubbleSize,
                        binCenter: binCenter,
                        captureRadius: _binCaptureRadius,
                      );
                      if (proximity.inCaptureZone) {
                        _dismissToBin(
                          current + const Offset(_bubbleSize / 2, _bubbleSize / 2),
                          orbState,
                        );
                        return;
                      }
                      final snapped = snapHydroBubbleToEdge(
                        current,
                        _bubbleSize,
                        bounds,
                      );
                      setState(() {
                        _isDragging = false;
                        _inBinZone = false;
                        _binScale = 1.0;
                      });
                      _snapAnimation = Tween<Offset>(
                        begin: current,
                        end: snapped,
                      ).animate(
                        CurvedAnimation(
                          parent: _snapController,
                          curve: Curves.easeOutCubic,
                        ),
                      );
                      _snapController.forward(from: 0);
                    },
                    onPanCancel: () {
                      setState(() {
                        _isDragging = false;
                        _inBinZone = false;
                        _binScale = 1.0;
                      });
                    },
                    child: AnimatedScale(
                      scale: _inBinZone ? 0.84 : (_isDragging ? 1.06 : 1.0),
                      duration: const Duration(milliseconds: 140),
                      // The overlay owns drag/tap gestures. The orb's local
                      // deformation recognizer must not win this gesture arena.
                      child: IgnorePointer(
                        child: NimmyOrbWidget(
                          size: bubbleSize,
                          state: orbState,
                          audioLevel: orbState == NimmyOrbState.listening ||
                                  orbState == NimmyOrbState.speaking
                              ? 0.72
                              : 0.30,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HydroShatterPainter extends CustomPainter {
  const _HydroShatterPainter({required this.particles});

  final List<HydroShatterParticle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      final paint = Paint()
        ..color = p.color.withValues(alpha: p.alpha.clamp(0.0, 1.0));

      if (p.isBeam) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = p.radius * 0.8
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          p.position,
          p.position - p.velocity * 0.035,
          paint,
        );
      } else {
        paint.style = PaintingStyle.fill;
        canvas.drawCircle(p.position, p.radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HydroShatterPainter oldDelegate) => true;
}

class _HydroQuickAssistantSheet extends StatefulWidget {
  const _HydroQuickAssistantSheet({
    required this.onDismissToBin,
    required this.onOpenVoiceCenter,
    required this.onOpenStudio,
  });

  final VoidCallback onDismissToBin;
  final VoidCallback onOpenVoiceCenter;
  final VoidCallback onOpenStudio;

  @override
  State<_HydroQuickAssistantSheet> createState() =>
      _HydroQuickAssistantSheetState();
}

class _HydroQuickAssistantSheetState extends State<_HydroQuickAssistantSheet> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  int _lastHistoryLen = 0;
  bool _isListening = false;
  bool _finalHandled = false;

  static const _quickCommands = [
    'Remind me in 10 minutes to stretch',
    'Remember that I prefer hydro UI',
    'Schedule sync tomorrow at 5 PM',
  ];

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  VoiceGateway? _maybeVoiceGateway(BuildContext context) {
    try {
      return context.read<VoiceGateway>();
    } catch (_) {
      return null;
    }
  }

  PermissionService? _maybePermissions(BuildContext context) {
    try {
      return context.read<PermissionService>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _toggleMic() async {
    final controller = context.read<NimmyController>();
    final voice = _maybeVoiceGateway(context);
    final permissions = _maybePermissions(context);
    if (voice == null || permissions == null) {
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Voice service is unavailable in this view. Type below instead.',
      );
      return;
    }

    if (_isListening) {
      await voice.stopListening();
      if (!mounted) return;
      setState(() => _isListening = false);
      controller.setOrbState(
        NimmyOrbState.idle,
        message: 'Listening stopped. Edit or send your command below.',
      );
      return;
    }

    final status = await permissions.request(NimmyPermission.microphone);
    if (!mounted) return;
    if (status != NimmyPermissionStatus.allowed) {
      controller.setOrbState(
        NimmyOrbState.error,
        message:
            'Microphone permission is off. Type your command or enable mic in Permissions.',
      );
      return;
    }

    _finalHandled = false;
    final startResult = await voice.startCommandCapture(
      onTranscript: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _textController.text = text;
          _textController.selection = TextSelection.collapsed(
            offset: text.length,
          );
        });
        if (isFinal && !_finalHandled) {
          _finalHandled = true;
          unawaited(_finishVoiceCapture(text));
        }
      },
      onError: (err) {
        if (!mounted) return;
        setState(() => _isListening = false);
        controller.setOrbState(NimmyOrbState.error, message: err.message);
      },
      onStatus: (_) {},
    );

    if (!mounted) return;
    if (!startResult.started) {
      controller.setOrbState(
        NimmyOrbState.error,
        message: startResult.error?.message ??
            'Speech recognition is unavailable. Please type your command.',
      );
      return;
    }

    setState(() => _isListening = true);
    controller.setOrbState(
      NimmyOrbState.listening,
      message: 'Listening… Speak naturally.',
    );
  }

  Future<void> _finishVoiceCapture(String text) async {
    final voice = _maybeVoiceGateway(context);
    await voice?.stopListening();
    if (mounted) setState(() => _isListening = false);
    await _submitCommand(text, source: InteractionSource.voice);
  }

  Future<void> _submitCommand(
    String rawText, {
    InteractionSource source = InteractionSource.text,
  }) async {
    final text = rawText.trim();
    if (text.isEmpty) return;

    final controller = context.read<NimmyController>();
    FocusScope.of(context).unfocus();
    await controller.submitCommand(text, source: source);
    if (!mounted) return;
    _textController.clear();

    final proposal = controller.pendingProposal;
    if (proposal == null) return;

    final decision = await showNimmyConfirmationSheet(context, proposal);
    if (!mounted) return;

    switch (decision) {
      case ConfirmationDecision.confirm:
        final result = await controller.confirmPending();
        if (!mounted || result == null) return;
        if (result.success) {
          controller.setOrbState(NimmyOrbState.speaking);
          final voice = _maybeVoiceGateway(context);
          await voice?.speak(result.message);
          if (mounted) controller.setOrbState(NimmyOrbState.success);
        }
        break;
      case ConfirmationDecision.edit:
        await controller.cancelPending(reason: 'user_requested_edit');
        if (!mounted) return;
        _textController.text = proposal.originalText;
        _textController.selection = TextSelection.collapsed(
          offset: _textController.text.length,
        );
        break;
      case ConfirmationDecision.cancel || null:
        await controller.cancelPending();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final orbState = controller.orbState;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    if (controller.conversationHistory.length != _lastHistoryLen) {
      _lastHistoryLen = controller.conversationHistory.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          unawaited(
            _scrollController.animateTo(
              _scrollController.position.maxScrollExtent,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      });
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 42, 12, 12 + bottomInset),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF0EA5E9).withValues(alpha: 0.34),
                  const Color(0xFF0B2545).withValues(alpha: 0.92),
                  const Color(0xFF061224).withValues(alpha: 0.96),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: const Color(0xFFBAE6FD).withValues(alpha: 0.55),
                width: 1.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.28),
                  blurRadius: 34,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
          Row(
            children: [
              NimmyOrbWidget(
                size: 56,
                state: orbState,
                audioLevel: _isListening ? 0.72 : 0.28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Nimmy Hydro Assistant',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'State: ${orbState.name.toUpperCase()} • ${controller.aiBrainReachable ? "AI Brain Live" : (controller.isLocalOnly ? "Local Cognitive" : "Cloud Synced")}',
                      style: const TextStyle(
                        color: Color(0xFF7DD3FC),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Bubble Studio',
                onPressed: widget.onOpenStudio,
                icon: const Icon(
                  Icons.palette_outlined,
                  color: Color(0xFF7DD3FC),
                  size: 20,
                ),
              ),
              IconButton(
                tooltip: 'Open Voice Center',
                onPressed: widget.onOpenVoiceCenter,
                icon: const Icon(
                  Icons.open_in_full_rounded,
                  color: JadugarColors.lavender,
                  size: 20,
                ),
              ),
              IconButton(
                tooltip: 'Dismiss bubble to bin',
                onPressed: widget.onDismissToBin,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: Color(0xFFFDA4AF),
                  size: 20,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // State switcher pills for immediate visual/interaction control
          Row(
            children: [
              for (final st in const [
                NimmyOrbState.idle,
                NimmyOrbState.listening,
                NimmyOrbState.thinking,
                NimmyOrbState.speaking,
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: ChoiceChip(
                      label: Text(
                        st.name,
                        style: const TextStyle(fontSize: 11),
                      ),
                      selected: orbState == st,
                      onSelected: (_) => controller.setOrbState(st),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Live Conversation & Status Feed
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 190),
            child: controller.conversationHistory.isEmpty
                ? Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Text(
                      controller.assistantMessage,
                      style: TextStyle(
                        color: orbState == NimmyOrbState.error
                            ? const Color(0xFFFCA5A5)
                            : Colors.white.withValues(alpha: 0.92),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  )
                : ListView.separated(
                    controller: _scrollController,
                    shrinkWrap: true,
                    itemCount: controller.conversationHistory.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final turn = controller.conversationHistory[idx];
                      final isUser = turn.role == 'user';
                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 280),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isUser
                                ? const Color(0xFF0284C7).withValues(alpha: 0.45)
                                : (turn.isError
                                    ? const Color(0xFFF43F5E).withValues(alpha: 0.22)
                                    : Colors.white.withValues(alpha: 0.08)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isUser
                                  ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
                                  : Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Text(
                            turn.text,
                            style: TextStyle(
                              color: turn.isError
                                  ? const Color(0xFFFCA5A5)
                                  : Colors.white.withValues(alpha: 0.94),
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 10),

          // Quick Command Chips + Error Recovery Retry
          if (orbState == NimmyOrbState.error) ...[
            Builder(
              builder: (context) {
                final lastUserTurn = controller.conversationHistory.reversed
                    .where((t) => t.role == 'user')
                    .firstOrNull;
                if (lastUserTurn == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: const Icon(
                        Icons.refresh_rounded,
                        size: 16,
                        color: Color(0xFFFDA4AF),
                      ),
                      label: const Text(
                        'Retry last command',
                        style: TextStyle(fontSize: 11, color: Color(0xFFFFE4E6)),
                      ),
                      backgroundColor: const Color(0xFFF43F5E).withValues(alpha: 0.2),
                      side: BorderSide(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.45),
                      ),
                      onPressed: controller.isBusy
                          ? null
                          : () => _submitCommand(lastUserTurn.text),
                    ),
                  ),
                );
              },
            ),
          ],
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _quickCommands
                  .map(
                    (cmd) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        label: Text(cmd, style: const TextStyle(fontSize: 11)),
                        onPressed: controller.isBusy
                            ? null
                            : () => _submitCommand(cmd),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),

          // Command Input + Mic Trigger
          Row(
            children: [
              IconButton.filledTonal(
                tooltip: _isListening ? 'Stop listening' : 'Speak command',
                onPressed: controller.isBusy ? null : _toggleMic,
                icon: Icon(
                  _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                  color: _isListening
                      ? const Color(0xFF06B6D4)
                      : JadugarColors.magicalPurple,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _textController,
                  enabled: !controller.isBusy,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (v) => _submitCommand(v),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Ask Nimmy to remind, schedule, or remember…',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.08),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send',
                onPressed: controller.isBusy
                    ? null
                    : () => _submitCommand(_textController.text),
                icon: const Icon(Icons.arrow_upward_rounded),
              ),
            ],
          ),
        ],
      ),
    ),
          Positioned(
            top: -50,
            child: IgnorePointer(
              child: NimmyOrbWidget(
                size: 86,
                state: orbState,
                peeking: true,
                audioLevel: _isListening ? 0.72 : 0.28,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
