import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/config/app_config.dart';
import '../../services/auth/auth_service.dart';
import '../../services/voice/voice_gateway_factory.dart';
import '../../widgets/paper_surface.dart';
import '../../widgets/reminder_review.dart';
import '../../models/tool_action.dart';
import '../../models/reminder.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/livekit_voice_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../widgets/confirmation_sheet.dart';
import '../../models/nimmy_state.dart';

class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key, this.compose, this.cloudVoice = false});
  final bool cloudVoice;
  final String? compose;

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  final _textController = TextEditingController();
  final _focusNode = FocusNode();
  bool _isListening = false;
  bool _finalTranscriptHandled = false;
  VoiceGateway? _voiceService;
  bool _initializing = false;
  bool _ownsGateway = false;
  WakeWordService? _wakeWordService;
  StreamSubscription? _wakeSubscription;

  bool _typing = false;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    final prefix = switch (widget.compose) {
      'reminder' => 'Remind me ',
      'memory' => 'Remember that ',
      _ => '',
    };
    if (prefix.isNotEmpty) {
      _typing = true;
      _textController.value = TextEditingValue(
        text: prefix,
        selection: TextSelection.collapsed(offset: prefix.length),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initializing || _voiceService != null) return;
    final shared = context.read<VoiceGateway>();
    if (widget.cloudVoice && shared is! LiveKitVoiceService) {
      _initializing = true;
      unawaited(_prepareCloud());
      return;
    }
    _voiceService = shared;
    _bindWakeWord();
  }

  Future<void> _prepareCloud() async {
    final gateway = await createVoiceGateway(
      config: context.read<AppConfig>(),
      authService: context.read<AuthService>(),
      requestCloudVoice: true,
    );
    if (!mounted) {
      await gateway.shutdown();
      return;
    }
    setState(() {
      _voiceService = gateway;
      _ownsGateway = true;
      _initializing = false;
    });
    _bindWakeWord();
  }

  void _bindWakeWord() {
    if (_wakeWordService == null) {
      _wakeWordService = context.read<WakeWordService>();
      _wakeSubscription = _wakeWordService!.detections.listen(_onWakeDetected);
      _initializeHandsFree();
    }
  }

  @override
  void dispose() {
    final voice = _voiceService;
    if (_ownsGateway) {
      unawaited(voice?.shutdown());
    } else if (voice is LiveKitVoiceService) {
      unawaited(voice.endSession());
    } else {
      voice?.cancelListening();
      voice?.stopSpeaking();
    }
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
    final voice = _voiceService;
    if (voice == null) return;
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
      onSoundLevel: (level) {
        if (mounted &&
            level.isFinite &&
            !MediaQuery.disableAnimationsOf(context)) {
          setState(
            () => _level = (level.abs() / 40).clamp(0.0, 1.0).toDouble(),
          );
        }
      },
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
    await _voiceService?.stopListening();
    if (!mounted) return;
    setState(() => _isListening = false);
    await _submit(text, source: InteractionSource.voice);
    if (handsFree && mounted) await _wakeWordService!.resume();
  }

  Future<void> _toggleListening() async {
    final voice = _voiceService;
    if (voice == null) return;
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
        message: 'Microphone access is off. You can type instead or enable it in Permissions.',
      );
      return;
    }

    await _captureCommand();
    if (mounted && _isListening) {
      controller.setOrbState(NimmyOrbState.listening, message: 'Listening…');
    }
  }

  Future<void> _submit(
    String value, {
    InteractionSource source = InteractionSource.text,
  }) async {
    final text = value.trim();
    if (text.isEmpty) return;
    _textController.clear();
    FocusScope.of(context).unfocus();
    final controller = context.read<NimmyController>();
    final mission = RegExp(r'^(?:create (?:a )?mission|new mission|mission banao|mission bana do|mission)\s*[:,-]?\s+(.+)$',
      caseSensitive: false).firstMatch(text);
    if (mission != null) {
      await context.push(Uri(path: '/missions', queryParameters: {'draft': mission.group(1)!}).toString());
      return;
    }
    await controller.submitCommand(text, source: source);
    if (!mounted) return;

    if (controller.pendingProposal == null) {
      if (source == InteractionSource.voice &&
          controller.assistantMessage.isNotEmpty) {
        controller.setOrbState(NimmyOrbState.speaking);
        await _voiceService?.speak(controller.assistantMessage);
        if (mounted) controller.setOrbState(NimmyOrbState.idle);
      }
      return;
    }

    final proposal = controller.pendingProposal!;
    CreateReminderInput? reviewed;
    final ConfirmationDecision? decision;
    if (proposal.input case final CreateReminderInput input) {
      reviewed = await Navigator.push<CreateReminderInput>(
        context,
        MaterialPageRoute(builder: (_) => ReminderReview(input: input)),
      );
      decision = reviewed == null
          ? ConfirmationDecision.cancel
          : ConfirmationDecision.confirm;
    } else {
      decision = await showNimmyConfirmationSheet(context, proposal);
    }
    if (!mounted) return;
    switch (decision) {
      case ConfirmationDecision.confirm:
        final result = await controller.confirmPending(
          expectedProposal: proposal,
          reviewedReminder: reviewed,
        );
        if (!mounted || result == null) return;
        if (result.success) {
          controller.setOrbState(NimmyOrbState.speaking);
          await _voiceService?.speak(result.message);
          if (mounted) controller.setOrbState(NimmyOrbState.success);
        }
        break;
      case ConfirmationDecision.edit:
        await controller.cancelPending(reason: 'user_requested_edit');
        if (!mounted) return;
        setState(() => _typing = true);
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

  Future<void> _openCorrectionDialog(String originalMessage) async {
    final editor = TextEditingController();
    final corrected = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Correct Nimmy'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What should Nimmy have done or remembered instead?',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: editor,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'e.g., No, 9 PM instead of 8 PM',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, editor.text.trim()),
            child: const Text('Submit correction'),
          ),
        ],
      ),
    );
    editor.dispose();
    if (corrected == null || corrected.isEmpty || !mounted) return;
    await context.read<NimmyController>().submitCorrection(
      originalText: originalMessage,
      correctedText: corrected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    return PaperSurface(
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text(
            widget.cloudVoice || _voiceService is LiveKitVoiceService
                ? 'LiveKit voice'
                : 'Voice',
          ),
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.pop(),
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (route) => context.push(route),
              itemBuilder: (_) => const [
                PopupMenuItem(value: '/audit', child: Text('Activity history')),
                PopupMenuItem(
                  value: '/permissions',
                  child: Text('Permissions'),
                ),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Image.asset(
                'assets/paper/orb.webp',
                height: 220,
                excludeFromSemantics: true,
              ),
              if (_isListening)
                ExcludeSemantics(
                  child: SizedBox(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (final height in const [
                          4,
                          8,
                          14,
                          20,
                          12,
                          24,
                          30,
                          18,
                          12,
                          22,
                          10,
                          6,
                        ])
                          Container(
                            width: 4,
                            height: 3 + height * _level,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: PaperSurface.plum,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Semantics(
                liveRegion: true,
                child: Text(
                  _isListening ? 'Listening…' : controller.assistantMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: 'serif', fontSize: 22),
                ),
              ),
              const SizedBox(height: 18),
              if (_typing || _textController.text.isNotEmpty)
                TextField(
                  controller: _textController,
                  focusNode: _focusNode,
                  autofocus: _typing,
                  readOnly: _isListening,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: PaperSurface.lavender,
                    hintText: 'Type your request',
                    suffixIcon: IconButton(
                      tooltip: 'Send',
                      icon: const Icon(Icons.send),
                      onPressed: controller.isBusy || _isListening
                          ? null
                          : () => _submit(_textController.text),
                    ),
                  ),
                ),
              if (controller.warning != null) Text(controller.warning!),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: controller.isBusy || _initializing
                    ? null
                    : _toggleListening,
                icon: Icon(_isListening ? Icons.stop : Icons.mic_none),
                label: Text(
                  _isListening ? 'Stop listening' : 'Start listening',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  if (_isListening) await _toggleListening();
                  if (!mounted) return;
                  setState(() => _typing = true);
                  _focusNode.requestFocus();
                },
                icon: const Icon(Icons.keyboard),
                label: const Text('Type instead'),
              ),
              for (final turn in controller.conversationHistory.reversed)
                ListTile(
                  title: Text(turn.text),
                  subtitle: turn.role == 'user'
                      ? null
                      : TextButton(
                          onPressed: () => _openCorrectionDialog(turn.text),
                          child: const Text('Correct Nimmy'),
                        ),
                ),
              if (controller.isLocalOnly)
                const Text('Local mode', textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
