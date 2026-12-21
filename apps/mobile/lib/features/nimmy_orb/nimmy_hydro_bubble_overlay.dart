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
import '../../models/tool_action.dart';
import '../../services/voice/wake_word_service.dart';
import '../../services/voice/speech_level_normalizer.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_service.dart';
import '../../widgets/confirmation_sheet.dart';
import 'hydro_bubble_physics.dart';
import 'hydro_droplet_orb.dart';
import 'nimmy_orb_widget.dart';

/// Floating draggable Hydro AI Assistant Bubble with bottom Drag-to-Bin
/// particle shatter/dissolve and a real command/chat assistant panel.
class NimmyHydroBubbleOverlay extends StatefulWidget {
  const NimmyHydroBubbleOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<NimmyHydroBubbleOverlay> createState() =>
      _NimmyHydroBubbleOverlayState();
}

class _NimmyHydroBubbleOverlayState extends State<NimmyHydroBubbleOverlay>
    with TickerProviderStateMixin {
  double _bubbleSize = 74;
  bool _reducedMotion = false;
  bool _haptics = true;
  bool _companionStyle = false;
  Offset? _dragDeformation;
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
    _snapController =
        AnimationController(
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
      bottomInset:
          padding.bottom + 94 + MediaQuery.viewInsetsOf(context).bottom,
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
    if (_reducedMotion) return;
    final primary = switch (orbState) {
      NimmyOrbState.listening => const Color(0xFF06B6D4),
      NimmyOrbState.thinking => const Color(0xFF8B5CF6),
      NimmyOrbState.speaking ||
      NimmyOrbState.success => const Color(0xFF10B981),
      NimmyOrbState.error => const Color(0xFFF43F5E),
      _ => const Color(0xFF38BDF8),
    };
    final accent = _companionStyle
        ? const Color(0xFFFBBF24)
        : const Color(0xFFB0F4F3);

    _shatterParticles = spawnHydroShatterParticles(
      origin: origin,
      primaryColor: primary,
      accentColor: accent,
      count: 38,
      includeBeams: _companionStyle,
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
    })..start();
  }

  void _dismissToBin(Offset dropOrigin, NimmyOrbState orbState) {
    if (_haptics) HapticFeedback.heavyImpact();
    _startShatterBurst(dropOrigin, orbState);
    setState(() {
      _isDragging = false;
      _inBinZone = false;
      _binScale = 1.0;
      _isDismissed = true;
      _dragDeformation = null;
    });
  }

  void _restoreBubble(HydroViewportBounds bounds) {
    if (_haptics) HapticFeedback.selectionClick();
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
    if (_haptics) HapticFeedback.lightImpact();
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
    _bubbleSize = bubbleSize;
    _haptics = companionConfig.vibrationHaptics;
    _companionStyle = companionConfig.orbStyle != NimmyOrbStyle.droplets;
    _reducedMotion =
        MediaQuery.disableAnimationsOf(context) ||
        companionConfig.batterySaverAnimation ||
        !TickerMode.valuesOf(context).enabled;
    if (_reducedMotion) {
      _snapController.stop();
      _shatterTicker?.stop();
      _shatterParticles = const [];
    }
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
                          color: JadugarColors.midnightPurple.withValues(
                            alpha: 0.92,
                          ),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0xFF38BDF8)
                                .withValues(alpha: 0.55),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF38BDF8)
                                  .withValues(alpha: 0.25),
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
                    duration: _reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    child: Container(
                      width: _binSize,
                      height: _binSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _inBinZone
                            ? const Color(0xFFF43F5E).withValues(alpha: 0.34)
                            : JadugarColors.midnightPurple.withValues(
                                alpha: 0.88,
                              ),
                        border: Border.all(
                          color: _inBinZone
                              ? const Color(0xFFF43F5E)
                              : Colors.white.withValues(alpha: 0.35),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                (_inBinZone
                                        ? const Color(0xFFF43F5E)
                                        : const Color(0xFF38BDF8))
                                    .withValues(
                                      alpha: _inBinZone ? 0.55 : 0.22,
                                    ),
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
                  hint:
                      'Tap to open assistant or drag to bottom bin to dismiss',
                  child: GestureDetector(
                    key: const Key('hydro_assistant_bubble'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openAssistantSheet(
                      context,
                      pos + Offset(_bubbleSize / 2, _bubbleSize / 2),
                      bounds,
                    ),
                    onDoubleTap: () {
                      if (_haptics) HapticFeedback.selectionClick();
                      context.push('/voice');
                    },
                    onLongPress: () {
                      if (_haptics) HapticFeedback.mediumImpact();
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
                        if (_haptics) HapticFeedback.selectionClick();
                      }
                      setState(() {
                        _position = updated;
                        _dragDeformation = Offset.lerp(
                          _dragDeformation ?? Offset.zero,
                          details.delta / (_bubbleSize * 0.15),
                          0.35,
                        );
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
                          current + Offset(_bubbleSize / 2, _bubbleSize / 2),
                          orbState,
                        );
                        return;
                      }
                      final snapped = companionConfig.autoEdgeSnap
                          ? snapHydroBubbleToEdge(current, _bubbleSize, bounds)
                          : clampHydroBubblePosition(
                              current,
                              _bubbleSize,
                              bounds,
                            );
                      setState(() {
                        _isDragging = false;
                        _inBinZone = false;
                        _binScale = 1.0;
                      });
                      _dragDeformation = null;
                      if (_reducedMotion) {
                        setState(() => _position = snapped);
                        return;
                      }
                      _snapAnimation =
                          Tween<Offset>(begin: current, end: snapped).animate(
                            CurvedAnimation(
                              parent: _snapController,
                              curve: Curves.easeOutCubic,
                            ),
                          );
                      _snapController.forward(from: 0);
                    },
                    onPanCancel: () {
                      setState(() {
                        _dragDeformation = null;
                        _isDragging = false;
                        _inBinZone = false;
                        _binScale = 1.0;
                      });
                    },
                    child: AnimatedScale(
                      scale: _inBinZone ? 0.84 : (_isDragging ? 1.06 : 1.0),
                      duration: _reducedMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      // The overlay owns drag/tap gestures. The orb's local
                      // deformation recognizer must not win this gesture arena.
                      child: IgnorePointer(
                        child: NimmyOrbWidget(
                          size: bubbleSize,
                          state: orbState,
                          audioLevel: null,
                          dragDeformation: _dragDeformation,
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
        canvas.drawLine(p.position, p.position - p.velocity * 0.035, paint);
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

class _HydroQuickAssistantSheetState extends State<_HydroQuickAssistantSheet>
    with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _audioOwner = Object();
  final _normalizer = SpeechLevelNormalizer();
  int _lastHistoryLen = 0;
  int _captureEpoch = 0;
  int _requestEpoch = 0;
  int? _captureInteraction;
  int? _requestInteraction;
  int? _ownedGeneration;
  int? _ownedSession;
  ToolProposal? _ownedProposal;
  NimmyController? _controller;
  VoiceGateway? _voice;
  WakeWordService? _wake;
  PermissionService? _permissions;
  bool _isListening = false;
  bool _startingMic = false;
  bool _cleaningAudio = false;
  bool _audioFailed = false;
  Future<bool>? _acquisition;
  Future<VoiceCaptureStartResult>? _pendingStart;
  Future<void>? _mediaCleanup;
  bool _resumeWakeAfterCleanup = false;
  bool _submitting = false;
  bool _speaking = false;
  bool _finalHandled = false;
  double? _audioLevel;
  String? _voiceWarning;
  String? _lastReply;

  static const _quickCommands = [
    'Remind me in 10 minutes to stretch',
    'Remember that I prefer jasmine tea',
    'Schedule a meeting tomorrow at 5 PM',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = context.read<NimmyController>();
    if (_controller != null && !identical(_controller, nextController)) {
      _captureEpoch++;
      _requestEpoch++;
      _revokeOwnedRequest(notify: false);
      unawaited(_endMedia(resumeWake: false).catchError((Object _) {}));
      _isListening = false;
      _startingMic = false;
      _submitting = false;
      _speaking = false;
      _audioLevel = null;
      _voiceWarning = null;
    }
    _controller = nextController;
    _voice = context.read<VoiceGateway?>();
    _wake = context.read<WakeWordService?>();
    _permissions = context.read<PermissionService?>();
  }

  bool _ownerCurrent(int session) =>
      mounted &&
      _controller?.sessionGeneration == session &&
      _controller?.sessionActive == true &&
      identical(_controller, context.read<NimmyController>());

  bool _captureCurrent(int epoch, int session) =>
      _ownerCurrent(session) &&
      _captureEpoch == epoch &&
      _controller?.interactionGeneration == _captureInteraction;

  bool _requestCurrent(int epoch, int session) =>
      _ownerCurrent(session) &&
      _requestEpoch == epoch &&
      _controller?.interactionGeneration == _requestInteraction;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        (_isListening || _startingMic || _speaking || _submitting)) {
      unawaited(_cancelInteraction(resumeWake: false));
    }
  }

  void _revokeOwnedRequest({required bool notify}) {
    final controller = _controller;
    if (controller == null ||
        _ownedGeneration == null ||
        controller.sessionGeneration != _ownedSession) {
      return;
    }
    unawaited(
      controller.cancelPending(
        reason: 'assistant_view_closed_or_cancelled',
        expectedProposal: _ownedProposal,
        expectedGeneration: _ownedGeneration,
        notify: notify,
      ),
    );
    _ownedGeneration = null;
    _ownedProposal = null;
  }

  Future<bool> _acquireAudio() async {
    final acquisition = _wake!.acquireAudio(_audioOwner);
    _acquisition = acquisition;
    try {
      return await acquisition;
    } finally {
      if (identical(_acquisition, acquisition)) _acquisition = null;
    }
  }

  Future<void> _endMedia({required bool resumeWake}) {
    final existing = _mediaCleanup;
    if (existing != null) {
      if (!resumeWake) _resumeWakeAfterCleanup = false;
      return existing;
    }
    _resumeWakeAfterCleanup = resumeWake;
    final controller = _controller;
    final session = controller?.sessionGeneration;
    final wake = _wake;
    final voice = _voice;
    final acquisition = _acquisition;
    final start = _pendingStart;
    late final Future<void> cleanup;
    cleanup =
        Future<void>.microtask(() async {
          if (acquisition != null) await acquisition;
          if (start != null) {
            try {
              await start;
            } catch (_) {
              // Even failed startup may have allocated microphone resources.
            }
          }
          if (wake == null || !wake.audioOwnedBy(_audioOwner)) return;
          await voice?.cancelListening();
          if (voice is VoiceService) controller?.personalAi?.stopVoice();
          final speechStopped = await voice?.stopSpeaking() ?? true;
          if (!speechStopped) {
            // Keep the lease while cleanup is unconfirmed; text stays available.
            throw StateError('Audio stop was not confirmed.');
          }
          await wake.releaseAudio(
            _audioOwner,
            resumeWake:
                _resumeWakeAfterCleanup &&
                mounted &&
                identical(_controller, controller) &&
                controller?.sessionActive == true &&
                controller?.sessionGeneration == session,
          );
        }).whenComplete(() {
          if (identical(_mediaCleanup, cleanup)) _mediaCleanup = null;
        });
    _mediaCleanup = cleanup;
    return cleanup;
  }

  Future<void> _releaseAfterCaptureFailure() async {
    if (mounted) setState(() => _cleaningAudio = true);
    try {
      await _endMedia(resumeWake: false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _audioFailed = true;
          _voiceWarning = 'Voice cleanup was not confirmed. Use text or close this session before retrying audio.';
        });
      }
    } finally {
      if (mounted) setState(() => _cleaningAudio = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _captureEpoch++;
    _requestEpoch++;
    _revokeOwnedRequest(notify: false);
    unawaited(_endMedia(resumeWake: false).catchError((Object _) {}));
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _cancelInteraction({bool resumeWake = true}) async {
    final wasSpeaking = _speaking;
    final wasCapturing = _isListening || _startingMic;
    final session = _controller?.sessionGeneration;
    _captureEpoch++;
    _requestEpoch++;
    _revokeOwnedRequest(notify: true);
    final cancellationGeneration = _controller?.interactionGeneration;
    if (mounted) {
      setState(() {
        _isListening = false;
        _startingMic = false;
        _submitting = false;
        _speaking = false;
        _audioLevel = null;
        _cleaningAudio = true;
        _voiceWarning = 'Stopping audio. You can type while cleanup finishes.';
      });
    }
    try {
      await _endMedia(resumeWake: resumeWake);
      if (mounted) setState(() => _voiceWarning = null);
      if (mounted &&
          _controller?.sessionActive == true &&
          _controller?.sessionGeneration == session &&
          _controller?.interactionGeneration == cancellationGeneration &&
          (wasSpeaking || wasCapturing)) {
        _controller!.setOrbState(
          NimmyOrbState.idle,
          message: wasSpeaking
              ? 'Voice stop requested. The written result is still available.'
              : 'Capture cancelled. Edit the text or start again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _audioFailed = true;
          _voiceWarning = 'Audio cleanup was not confirmed. Use text or close this session before retrying audio.';
        });
      }
    } finally {
      if (mounted) setState(() => _cleaningAudio = false);
    }
  }

  Future<void> _toggleMic() async {
    if (_cleaningAudio) return;
    final controller = _controller!;
    final voice = _voice;
    final wake = _wake;
    final permissions = _permissions;
    if (_audioFailed) {
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Voice cleanup is unconfirmed. Type below or close and reopen this session.',
      );
      return;
    }
    if (_isListening || _startingMic || _speaking) {
      await _cancelInteraction();
      return;
    }
    if (voice == null || wake == null || permissions == null) {
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Voice coordination is unavailable here. You can type below.',
      );
      return;
    }
    if (_submitting ||
        controller.isBusy ||
        controller.pendingProposal != null) {
      return;
    }
    final epoch = ++_captureEpoch;
    final session = controller.sessionGeneration;
    final cfg =
        context.read<CompanionSettingsController?>()?.config ??
        const NimmyCompanionConfig();
    _ownedSession = session;
    _ownedGeneration = controller.interactionGeneration;
    _captureInteraction = controller.interactionGeneration;
    _normalizer.reset();
    _finalHandled = false;
    setState(() {
      _startingMic = true;
      _audioLevel = null;
      _voiceWarning = null;
      _lastReply = null;
    });
    try {
      final permission = await permissions.request(NimmyPermission.microphone);
      if (!_captureCurrent(epoch, session)) return;
      if (permission != NimmyPermissionStatus.allowed) {
        setState(() => _startingMic = false);
        controller.setOrbState(
          NimmyOrbState.error,
          message: 'Microphone access is off. Type below or enable it in Permissions.',
        );
        return;
      }
      final acquired = await _acquireAudio();
      if (!_captureCurrent(epoch, session)) {
        if (acquired) await wake.releaseAudio(_audioOwner, resumeWake: false);
        return;
      }
      if (!acquired) {
        setState(() => _startingMic = false);
        controller.setOrbState(
          NimmyOrbState.error,
          message: 'Another audio session is active. Stop it or type below.',
        );
        return;
      }
      configureDeviceSpeech(
        voice,
        language: cfg.language.name,
        volume: cfg.voiceVolume,
      );
      if (!_captureCurrent(epoch, session)) return;
      final start = Future<VoiceCaptureStartResult>.microtask(
        () => voice.startCommandCapture(
          onTranscript: (text, finalTranscript) {
            if (!_captureCurrent(epoch, session)) return;
            setState(() {
              _textController.text = text;
              _textController.selection = TextSelection.collapsed(
                offset: text.length,
              );
            });
            if (finalTranscript && !_finalHandled) {
              _finalHandled = true;
              unawaited(_finishCapture(text, epoch, session));
            }
          },
          onError: (error) {
            if (!_captureCurrent(epoch, session)) return;
            _captureEpoch++;
            setState(() {
              _isListening = false;
              _startingMic = false;
              _audioLevel = null;
            });
            controller.setOrbState(NimmyOrbState.error, message: error.message);
            unawaited(_releaseAfterCaptureFailure());
          },
          onStatus: (_) {},
          onSoundLevel: (sample) {
            if (!_captureCurrent(epoch, session) || _finalHandled) return;
            final level = _normalizer.add(sample);
            if (level != null) setState(() => _audioLevel = level);
          },
        ),
      );
      _pendingStart = start;
      late final VoiceCaptureStartResult result;
      try {
        result = await start;
      } finally {
        if (identical(_pendingStart, start)) _pendingStart = null;
      }
      if (!_captureCurrent(epoch, session)) {
        if (!_finalHandled) {
          if (mounted) {
            setState(() {
              _startingMic = false;
              _isListening = false;
              _audioLevel = null;
            });
          }
          await _releaseAfterCaptureFailure();
        }
        return;
      }
      if (_finalHandled) return;
      setState(() {
        _startingMic = false;
        _isListening = result.started;
      });
      if (result.started) {
        controller.setOrbState(
          NimmyOrbState.listening,
          message: 'Listening. Speak your command.',
        );
      } else {
        controller.setOrbState(
          NimmyOrbState.error,
          message:
              result.error?.message ??
              'Speech is unavailable. Type below instead.',
        );
        await _releaseAfterCaptureFailure();
      }
    } catch (_) {
      if (!_captureCurrent(epoch, session)) return;
      setState(() {
        _startingMic = false;
        _isListening = false;
        _audioLevel = null;
      });
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Voice could not start. You can type your request.',
      );
      await _releaseAfterCaptureFailure();
    }
  }

  Future<void> _finishCapture(String text, int epoch, int session) async {
    if (!_captureCurrent(epoch, session)) return;
    _captureEpoch++;
    final finishedEpoch = _captureEpoch;
    setState(() {
      _isListening = false;
      _startingMic = false;
      _audioLevel = null;
    });
    _controller!.setOrbState(
      NimmyOrbState.transcribing,
      message: 'Finishing the transcript…',
    );
    var captureStopped = false;
    try {
      final start = _pendingStart;
      if (start != null) await start;
      if (!_captureCurrent(finishedEpoch, session)) return;
      await _voice?.stopListening();
      captureStopped = true;
      if (!_captureCurrent(finishedEpoch, session)) return;
      if (text.trim().isEmpty) {
        _controller!.setOrbState(
          NimmyOrbState.idle,
          message: 'No speech was captured. Try again or type below.',
        );
        return;
      }
      await _submitCommand(text, source: InteractionSource.voice);
    } catch (_) {
      if (_captureCurrent(finishedEpoch, session)) {
        _controller!.setOrbState(
          NimmyOrbState.error,
          message: 'The transcript could not be finalized. Edit the text and send it again.',
        );
        await _releaseAfterCaptureFailure();
      }
    } finally {
      if (captureStopped && _captureEpoch == finishedEpoch) {
        await _wake?.releaseAudio(
          _audioOwner,
          resumeWake: _captureCurrent(finishedEpoch, session),
        );
      }
    }
  }

  Future<void> _speakReply(
    String text,
    int request,
    int session, {
    required bool actionCompleted,
  }) async {
    if (!mounted || !_requestCurrent(request, session)) return;
    final cfg =
        context.read<CompanionSettingsController?>()?.config ??
        const NimmyCompanionConfig();
    if (!cfg.voiceTtsEnabled || _audioFailed || _cleaningAudio) return;
    final voice = _voice;
    final wake = _wake;
    if (voice == null || wake == null) return;
    if (voice is VoiceService) {
      final turns = _controller!.conversationHistory;
      if (turns.isEmpty ||
          turns.last.intent != 'personal_ai_conversation' ||
          turns.last.isError || turns.last.text != text ||
          _controller?.personalAi?.hasVoiceReply(text) != true) {
        // Local actions remain readable; never upload their private content or
        // fall back to the device's robotic speech engine.
        return;
      }
    }
    final acquired = await _acquireAudio();
    if (!_requestCurrent(request, session)) {
      if (acquired) await wake.releaseAudio(_audioOwner, resumeWake: false);
      return;
    }
    var completed = false;
    if (acquired) {
      setState(() {
        _speaking = true;
        _audioLevel = null;
      });
      _controller!.setOrbState(NimmyOrbState.speaking);
      try {
        configureDeviceSpeech(
          voice,
          language: cfg.language.name,
          volume: cfg.voiceVolume,
        );
        if (_requestCurrent(request, session)) {
          if (voice is VoiceService) {
            bool current() => _requestCurrent(request, session);
            final wav = await _controller?.personalAi?.renderReply(
              text, current: current,
            );
            completed = wav != null && current() &&
                (await const MethodChannel('ai.nimmy.nimmy/bridge')
                    .invokeMethod<bool>('playNaturalVoice', {
                      'wav': wav, 'volume': cfg.voiceVolume.clamp(0.0, 1.0),
                    }) ?? false);
          } else {
            completed = await voice.speak(text);
          }
        }
      } catch (_) {
        completed = false;
      } finally {
        if (mounted && _requestEpoch == request) {
          setState(() => _speaking = false);
          await wake.releaseAudio(
            _audioOwner,
            resumeWake: _requestCurrent(request, session),
          );
        }
      }
    }
    if (!mounted || !_requestCurrent(request, session)) return;
    if (completed) {
      _controller!.setOrbState(
        actionCompleted ? NimmyOrbState.success : NimmyOrbState.idle,
      );
    } else {
      setState(() {
        _lastReply = text;
        _voiceWarning =
            'Voice reply unavailable. The written result below is still valid.';
      });
      _controller!.setOrbState(
        NimmyOrbState.error,
        message: '$text Voice playback was not completed.',
      );
    }
  }

  Future<void> _submitCommand(
    String rawText, {
    InteractionSource source = InteractionSource.text,
  }) async {
    final text = rawText.trim();
    final controller = _controller!;
    if (text.isEmpty ||
        _submitting ||
        _startingMic ||
        _isListening ||
        controller.isBusy ||
        controller.pendingProposal != null) {
      return;
    }
    final request = ++_requestEpoch;
    final session = controller.sessionGeneration;
    _ownedSession = session;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _voiceWarning = _cleaningAudio
          ? 'Stopping audio. You can type while cleanup finishes.'
          : (_audioFailed
                ? 'Voice is unavailable in this session; text is still usable.'
                : null);
      _lastReply = null;
    });
    try {
      final submitted = controller.submitCommand(text, source: source);
      _ownedGeneration = controller.interactionGeneration;
      _requestInteraction = controller.interactionGeneration;
      await submitted;
      if (!mounted || !_requestCurrent(request, session)) return;
      _textController.clear();
      final proposal = controller.pendingProposal;
      _ownedProposal = proposal;
      if (proposal == null) {
        if (source == InteractionSource.voice) {
          await _speakReply(
            controller.assistantMessage,
            request,
            session,
            actionCompleted: false,
          );
        }
        return;
      }
      final decision = await showNimmyConfirmationSheet(context, proposal);
      if (!mounted || !_requestCurrent(request, session)) return;
      switch (decision) {
        case ConfirmationDecision.confirm:
          final executing = controller.confirmPending(
            expectedProposal: proposal,
          );
          _ownedGeneration = controller.interactionGeneration;
          _requestInteraction = controller.interactionGeneration;
          final result = await executing;
          if (!_requestCurrent(request, session) || result == null) return;
          _ownedProposal = null;
          _ownedGeneration = null;
          if (result.success) {
            final spoken = [
              result.message,
              if (result.warning != null) result.warning!,
            ].join(' ');
            await _speakReply(spoken, request, session, actionCompleted: true);
          }
          break;
        case ConfirmationDecision.edit:
          final cancellation = controller.cancelPending(
            reason: 'user_requested_edit',
            expectedProposal: proposal,
            expectedGeneration: _ownedGeneration,
          );
          _requestInteraction = controller.interactionGeneration;
          await cancellation;
          if (!mounted || !_requestCurrent(request, session)) return;
          _textController.text = proposal.originalText;
          _textController.selection = TextSelection.collapsed(
            offset: proposal.originalText.length,
          );
          break;
        case ConfirmationDecision.cancel || null:
          final cancellation = controller.cancelPending(
            expectedProposal: proposal,
            expectedGeneration: _ownedGeneration,
          );
          _requestInteraction = controller.interactionGeneration;
          await cancellation;
          break;
      }
    } finally {
      if (mounted && _requestEpoch == request) {
        final stillCurrent = _requestCurrent(request, session);
        _ownedGeneration = null;
        _ownedProposal = null;
        setState(() => _submitting = false);
        if (!_audioFailed && !_cleaningAudio) {
          await _wake?.releaseAudio(_audioOwner, resumeWake: stillCurrent);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final orbState = controller.orbState;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final blocked =
        controller.isBusy || _submitting || _isListening || _startingMic;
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
          Material(
            color: const Color(0xFF0A171D),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: const BorderSide(color: Color(0xFF2A4147)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NimmyOrbWidget(
                        size: 56,
                        state: orbState,
                        audioLevel: _audioLevel,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Nimmy Hydro Assistant',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${nimmyOrbStatusLabel(orbState)} · Saved on this device',
                              style: const TextStyle(
                                color: Color(0xFF93BFC4),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Bubble Studio',
                        onPressed: widget.onOpenStudio,
                        icon: const Icon(Icons.palette_outlined, size: 20),
                      ),
                      IconButton(
                        tooltip: 'Open Voice Center',
                        onPressed: widget.onOpenVoiceCenter,
                        icon: const Icon(Icons.open_in_full_rounded, size: 20),
                      ),
                      IconButton(
                        tooltip: 'Dismiss bubble to bin',
                        onPressed: widget.onDismissToBin,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_voiceWarning != null) ...[
                    Text(
                      _voiceWarning!,
                      key: const Key('hydro_voice_warning'),
                      style: const TextStyle(
                        color: Color(0xFFE6BB78),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_isListening || _startingMic || _speaking || _submitting)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _cancelInteraction(),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: Text(
                          _speaking ? 'Stop voice reply' : 'Cancel interaction',
                        ),
                      ),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 190),
                    child: controller.conversationHistory.isEmpty
                        ? Text(
                            controller.assistantMessage,
                            style: const TextStyle(
                              color: Color(0xFFD9E8EC),
                              height: 1.5,
                            ),
                          )
                        : ListView.separated(
                            controller: _scrollController,
                            shrinkWrap: true,
                            itemCount: controller.conversationHistory.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final turn = controller.conversationHistory[i];
                              return Align(
                                alignment: turn.role == 'user'
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 280,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(
                                      alpha: 0.055,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Text(
                                    turn.text,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: turn.isError
                                          ? const Color(0xFFFCA5A5)
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),
                  if (orbState == NimmyOrbState.error && _lastReply == null)
                    Builder(
                      builder: (_) {
                        final last = controller.conversationHistory.reversed
                            .where((t) => t.role == 'user')
                            .firstOrNull;
                        return last == null
                            ? const SizedBox.shrink()
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: ActionChip(
                                  label: const Text('Retry last command'),
                                  onPressed: blocked
                                      ? null
                                      : () => _submitCommand(last.text),
                                ),
                              );
                      },
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final cmd in _quickCommands)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              label: Text(
                                cmd,
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: blocked
                                  ? null
                                  : () => _submitCommand(cmd),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      IconButton.filledTonal(
                        tooltip: _cleaningAudio
                            ? 'Stopping audio'
                            : ((_isListening || _startingMic)
                                  ? 'Cancel capture'
                                  : 'Speak command'),
                        onPressed: _cleaningAudio || (_submitting && !_speaking)
                            ? null
                            : _toggleMic,
                        icon: Icon(
                          _isListening ? Icons.stop_rounded : Icons.mic_rounded,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _textController,
                          enabled: !blocked,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (v) => _submitCommand(v),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText:
                                'Ask Nimmy to remind, schedule, or remember…',
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.06),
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
                        onPressed: blocked
                            ? null
                            : () => _submitCommand(_textController.text),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: -50,
            child: IgnorePointer(
              child: NimmyOrbWidget(
                size: 86,
                state: orbState,
                audioLevel: _audioLevel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
