import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/jadugar_theme.dart';
import '../../models/reminder.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../widgets/confirmation_sheet.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';

class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  final _textController = TextEditingController();
  final _focusNode = FocusNode();
  bool _isListening = false;
  bool _finalTranscriptHandled = false;
  VoiceGateway? _voiceService;
  WakeWordService? _wakeWordService;
  StreamSubscription? _wakeSubscription;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _voiceService ??= context.read<VoiceGateway>();
    if (_wakeWordService == null) {
      _wakeWordService = context.read<WakeWordService>();
      _wakeSubscription = _wakeWordService!.detections.listen(_onWakeDetected);
      _initializeHandsFree();
    }
  }

  @override
  void dispose() {
    _voiceService?.cancelListening();
    _voiceService?.stopSpeaking();
    _voiceService?.shutdown();
    _wakeSubscription?.cancel();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _initializeHandsFree() async {
    final wake = _wakeWordService!;
    await wake.initialize();
    if (!mounted || !wake.canEnable || wake.isEnabled) return;
    await wake.enable();
  }

  Future<void> _onWakeDetected(_) async {
    if (!mounted || _isListening) return;
    final controller = context.read<NimmyController>();
    if (controller.isBusy) return;
    final wake = _wakeWordService!;
    await wake.pause(reason: 'voice_command_capture');
    if (!mounted) return;
    controller.setOrbState(
      NimmyOrbState.wakeDetected,
      message: 'I’m listening.',
    );
    await _captureCommand(handsFree: true);
  }

  Future<void> _captureCommand({bool handsFree = false}) async {
    final voice = context.read<VoiceGateway>();
    final controller = context.read<NimmyController>();
    _finalTranscriptHandled = false;
    if (mounted) setState(() => _isListening = true);
    final result = await voice.startCommandCapture(
      onTranscript: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _textController.text = text;
          _textController.selection = TextSelection.collapsed(
            offset: text.length,
          );
        });
        if (isFinal && !_finalTranscriptHandled) {
          _finalTranscriptHandled = true;
          unawaited(_finishCapture(text, handsFree: handsFree));
        }
      },
      onError: (error) {
        if (!mounted) return;
        setState(() => _isListening = false);
        controller.setOrbState(NimmyOrbState.error, message: error.message);
        if (handsFree) unawaited(_wakeWordService!.resume());
      },
      onStatus: (_) {},
      onSoundLevel: (level) {},
    );
    if (!mounted || result.started) return;
    setState(() => _isListening = false);
    controller.setOrbState(
      NimmyOrbState.error,
      message:
          result.error?.message ??
          'Speech recognition is unavailable. You can type instead.',
    );
    if (handsFree) await _wakeWordService!.resume();
  }

  Future<void> _finishCapture(String text, {required bool handsFree}) async {
    await context.read<VoiceGateway>().stopListening();
    if (mounted) setState(() => _isListening = false);
    await _submit(text, source: InteractionSource.voice);
    if (handsFree && mounted) await _wakeWordService!.resume();
  }

  Future<void> _toggleListening() async {
    final voice = context.read<VoiceGateway>();
    final controller = context.read<NimmyController>();
    if (_isListening) {
      await voice.stopListening();
      if (!mounted) return;
      setState(() => _isListening = false);
      controller.setOrbState(
        NimmyOrbState.idle,
        message: 'Listening stopped. You can edit the transcript below.',
      );
      return;
    }

    final permissionService = context.read<PermissionService>();
    final permission = await permissionService.request(
      NimmyPermission.microphone,
    );
    if (!mounted) return;
    if (permission != NimmyPermissionStatus.allowed) {
      controller.setOrbState(
        NimmyOrbState.error,
        message:
            'Microphone access is off. You can type instead or enable it in Permissions.',
      );
      return;
    }

    final started = (await voice.startCommandCapture(
      onTranscript: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _textController.text = text;
          _textController.selection = TextSelection.collapsed(
            offset: _textController.text.length,
          );
        });
        if (isFinal && !_finalTranscriptHandled) {
          _finalTranscriptHandled = true;
          unawaited(_finishCapture(text, handsFree: false));
        }
      },
      onError: (error) =>
          controller.setOrbState(NimmyOrbState.error, message: error.message),
      onStatus: (_) {},
    )).started;
    if (!mounted) return;
    if (!started) {
      controller.setOrbState(
        NimmyOrbState.error,
        message:
            'Speech recognition is unavailable on this device. Please type your request.',
      );
      return;
    }
    setState(() => _isListening = true);
    controller.setOrbState(
      NimmyOrbState.listening,
      message: 'Listening… Speak naturally.',
    );
  }

  Future<void> _submit(
    String value, {
    InteractionSource source = InteractionSource.text,
  }) async {
    final text = value.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final controller = context.read<NimmyController>();
    await controller.submitCommand(text, source: source);
    if (!mounted || controller.pendingProposal == null) return;

    final proposal = controller.pendingProposal!;
    final decision = await showNimmyConfirmationSheet(context, proposal);
    if (!mounted) return;
    switch (decision) {
      case ConfirmationDecision.confirm:
        final result = await controller.confirmPending();
        if (!mounted || result == null) return;
        if (result.success) {
          controller.setOrbState(NimmyOrbState.speaking);
          await context.read<VoiceGateway>().speak(result.message);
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
        _focusNode.requestFocus();
        break;
      case ConfirmationDecision.cancel || null:
        await controller.cancelPending();
        break;
    }
  }

  JadugarMascotExpression _expressionForState(NimmyOrbState state) {
    switch (state) {
      case NimmyOrbState.idle:
        return JadugarMascotExpression.happy;
      case NimmyOrbState.listening:
        return JadugarMascotExpression.thinking;
      case NimmyOrbState.wakeDetected:
        return JadugarMascotExpression.excited;
      case NimmyOrbState.transcribing:
        return JadugarMascotExpression.thinking;
      case NimmyOrbState.thinking:
        return JadugarMascotExpression.thinking;
      case NimmyOrbState.confirmation:
        return JadugarMascotExpression.confused;
      case NimmyOrbState.executing:
        return JadugarMascotExpression.working;
      case NimmyOrbState.speaking:
        return JadugarMascotExpression.excited;
      case NimmyOrbState.success:
        return JadugarMascotExpression.magicalSuccess;
      case NimmyOrbState.error:
        return JadugarMascotExpression.confused;
      case NimmyOrbState.cancelled:
        return JadugarMascotExpression.sleeping;
      case NimmyOrbState.offline:
        return JadugarMascotExpression.sleeping;
    }
  }

  bool _orbAnimating(NimmyOrbState state) {
    switch (state) {
      case NimmyOrbState.listening:
      case NimmyOrbState.wakeDetected:
      case NimmyOrbState.speaking:
        return true;
      case NimmyOrbState.idle:
      case NimmyOrbState.transcribing:
      case NimmyOrbState.thinking:
      case NimmyOrbState.confirmation:
      case NimmyOrbState.executing:
      case NimmyOrbState.success:
      case NimmyOrbState.error:
      case NimmyOrbState.cancelled:
      case NimmyOrbState.offline:
        return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final orbState = controller.orbState;
    final mascotExpression = _expressionForState(orbState);
    final isAnimating = _orbAnimating(orbState);

    return Scaffold(
      backgroundColor: JadugarColors.midnightPurple,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: JadugarSpacing.xs,
                vertical: JadugarSpacing.xs,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => context.pop(),
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: JadugarColors.softWhite,
                      size: 32,
                    ),
                  ),
                  const Expanded(
                    child: Text(
                      'Jadugar Nimmy',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: JadugarColors.softWhite,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Activity history',
                    onPressed: () => context.push('/audit'),
                    icon: const Icon(
                      Icons.history_rounded,
                      color: JadugarColors.lavender,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
            if (controller.isLocalOnly)
              const Padding(
                padding: EdgeInsets.only(top: JadugarSpacing.xs),
                child: MagicalStatusBadge(
                  label: 'LOCAL MODE • CLOUD SYNC NOT CONFIGURED',
                  color: JadugarColors.goldenAccent,
                  icon: Icons.cloud_off_outlined,
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(JadugarSpacing.lg),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight:
                        MediaQuery.sizeOf(context).height - 310 - bottomInset,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Magical mascot + orb combined
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          // Floating stars behind
                          const MagicalStarsBackground(starCount: 10),
                          // Wand glow when speaking/listening
                          if (orbState == NimmyOrbState.speaking ||
                              orbState == NimmyOrbState.listening)
                            WandGlow(
                              active: true,
                              glowColor: orbState == NimmyOrbState.speaking
                                  ? JadugarColors.softPink
                                  : JadugarColors.purpleGlow,
                            ),
                          // Magical voice orb
                          MagicalVoiceOrb(
                            size: 220,
                            state: orbState,
                            onTap: controller.isBusy ? null : _toggleListening,
                            audioLevel: _isListening ? 0.72 : 0.28,
                          ),
                          // Mascot overlay at bottom of orb
                          Positioned(
                            top: 220 * 0.55,
                            child: NimmyMascot(
                              expression: mascotExpression,
                              pose: JadugarMascotPose.holdingWand,
                              size: 110,
                              animating: isAnimating,
                              onTap: controller.isBusy
                                  ? null
                                  : _toggleListening,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: JadugarSpacing.xl),
                      // Assistant message — folded paper style
                      FoldedPaperCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: JadugarSpacing.lg,
                          vertical: JadugarSpacing.md,
                        ),
                        surfaceColor: JadugarColors.creamPaper,
                        border: Border.all(
                          color: JadugarColors.magicalPurple.withValues(alpha: 0.3),
                          width: 1.5,
                        ),
                        child: AnimatedSwitcher(
                          duration: JadugarDurations.medium,
                          child: Text(
                            controller.assistantMessage,
                            key: ValueKey(controller.assistantMessage),
                            textAlign: TextAlign.center,
                            style: JadugarTypography.spellText.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: orbState == NimmyOrbState.error
                                  ? Colors.red.shade700
                                  : JadugarColors.parchmentInk,
                            ),
                          ),
                        ),
                      ),
                      if (controller.warning != null) ...[
                        const SizedBox(height: JadugarSpacing.sm),
                        MagicalStatusBadge(
                          label: controller.warning!,
                          color: JadugarColors.goldenAccent,
                          icon: Icons.warning_amber_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Folded paper input area
            Container(
              margin: const EdgeInsets.only(
                left: JadugarSpacing.md,
                right: JadugarSpacing.md,
                bottom: JadugarSpacing.lg,
              ),
              child: FoldedPaperCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: JadugarSpacing.md,
                  vertical: JadugarSpacing.sm,
                ),
                surfaceColor: JadugarColors.creamPaper,
                border: Border.all(
                  color: JadugarColors.magicalPurple.withValues(alpha: 0.4),
                  width: 2,
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _textController,
                      focusNode: _focusNode,
                      enabled: !controller.isBusy,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _submit,
                      decoration: InputDecoration(
                        hintText: 'Ask Nimmy to remind or remember…',
                        hintStyle: TextStyle(
                          color: JadugarColors.parchmentMuted.withValues(alpha: 0.6),
                          fontStyle: FontStyle.italic,
                        ),
                        prefixIcon: const Icon(
                          Icons.keyboard_rounded,
                          color: JadugarColors.magicalPurple,
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Send',
                          onPressed: controller.isBusy
                              ? null
                              : () => _submit(_textController.text),
                          icon: const Icon(
                            Icons.arrow_upward_rounded,
                            color: JadugarColors.magicalPurple,
                          ),
                        ),
                        border: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: JadugarSpacing.md,
                          vertical: JadugarSpacing.md,
                        ),
                      ),
                    ),
                    const SizedBox(height: JadugarSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Use keyboard',
                          onPressed: () => _focusNode.requestFocus(),
                          icon: const Icon(
                            Icons.keyboard_rounded,
                            color: JadugarColors.magicalPurple,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: JadugarColors.magicalPurple.withValues(alpha: 0.1),
                            shape: const CircleBorder(),
                          ),
                        ),
                        const SizedBox(width: JadugarSpacing.lg),
                        Semantics(
                          button: true,
                          label: _isListening
                              ? 'Stop listening'
                              : 'Start listening',
                          child: AnimatedContainer(
                            duration: JadugarDurations.fast,
                            width: _isListening ? 80 : 70,
                            height: _isListening ? 80 : 70,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [
                                  JadugarColors.magicalPurple,
                                  JadugarColors.midnightPurple,
                                ],
                              ),
                              boxShadow: [
                                      colors: [
                                        JadugarColors.magicalPurple,
                                        JadugarColors.midnightPurple,
                                      ],
                                    ),
                              boxShadow: [
                                BoxShadow(
                                  color: JadugarColors.purpleGlow.withValues(
                                    alpha: _isListening ? 0.6 : 0.3,
                                  ),
                                  blurRadius: _isListening ? 20 : 12,
                                  spreadRadius: _isListening ? 2 : 0,
                                ),
                              ],
                            ),
                            child: IconButton(
                              onPressed: controller.isBusy
                                  ? null
                                  : _toggleListening,
                              icon: Icon(
                                _isListening
                                    ? Icons.stop_rounded
                                    : Icons.mic_rounded,
                                color: JadugarColors.softWhite,
                                size: 30,
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                shape: const CircleBorder(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: JadugarSpacing.lg),
                        IconButton.filledTonal(
                          tooltip: 'Permissions',
                          onPressed: () => context.push('/permissions'),
                          icon: const Icon(
                            Icons.shield_outlined,
                            color: JadugarColors.magicalPurple,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: JadugarColors.magicalPurple.withValues(alpha: 0.1),
                            shape: const CircleBorder(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
