import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/state/companion_settings_controller.dart';
import '../../core/config/app_config.dart';
import '../../models/companion_config.dart';
import '../../models/tool_action.dart';
import '../../models/reminder.dart';
import '../../services/auth/auth_service.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_gateway_factory.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/livekit_voice_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../services/voice/wake_activation_coordinator.dart';
import '../../services/voice/speech_level_normalizer.dart';
import '../../services/voice/natural_voice_envelope.dart';
import '../../services/voice/voice_approval_session.dart';
import '../../services/voice/wake_phrase_parser.dart';
import '../../widgets/confirmation_sheet.dart';
import '../../widgets/reminder_review.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';
import '../settings/ai_connection_entry.dart';
import 'voice_approval_control.dart';
import 'live_call.dart';
import 'microphone_admission.dart';

/// One in-memory, user-initiated Talk tap. A recreated route must not
/// reuse a previous tap to turn on the microphone after backgrounding.
class VoiceLaunchRequest {
  bool _consumed = false;
  bool consume() {
    if (_consumed) return false;
    _consumed = true;
    return true;
  }
}

class VoiceScreen extends StatefulWidget {
  const VoiceScreen({
    super.key,
    this.compose,
    this.cloudVoice = false,
    this.launchRequest,
  });
  final bool cloudVoice;
  final VoiceLaunchRequest? launchRequest;
  final String? compose;
  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> with WidgetsBindingObserver {
  final _textController = TextEditingController();
  final _focusNode = FocusNode();
  bool _isListening = false;
  bool _isStarting = false;
  bool _isStoppingCapture = false;
  bool _isSpeaking = false;
  int _captureGeneration = 0;
  int _playbackGeneration = 0;
  int? _ownedInteractionGeneration;
  NimmyController? _controller;
  Object? _captureAudioOwner;
  Object? _playbackAudioOwner;
  final Set<Object> _failedAudioStops = {};
  final _levels = SpeechLevelNormalizer();
  final _phraseParser = const WakePhraseParser();
  Future<VoiceCaptureStartResult>? _pendingStart;
  Timer? _captureDeadline;
  Timer? _playbackMeter;
  bool _finalTranscriptHandled = false;
  VoiceGateway? _voiceService;
  bool _initializing = false;
  bool _ownsGateway = false;
  String? _transportNotice;
  WakeWordService? _wakeWordService;
  WakeActivationCoordinator? _wakeCoordinator;
  bool _wakeActivationScheduled = false;
  bool _typing = false;
  int? _permissionDialog;
  int? _coveredPermission;
  double? _level;

  NimmyCompanionConfig get _preferences {
    try {
      return context.read<CompanionSettingsController>().config;
    } on ProviderNotFoundException {
      return const NimmyCompanionConfig();
    }
  }

  bool _captureCurrent(int capture, int owner, int interaction) =>
      mounted &&
      capture == _captureGeneration &&
      _controller?.sessionActive == true &&
      owner == _controller?.sessionGeneration &&
      interaction == _controller?.interactionGeneration;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefix = switch (widget.compose) {
      'reminder' => 'Remind me ',
      'memory' => 'Remember that ',
      _ => '',
    };
    // Only an explicit in-app Talk/orb tap supplies this extra. A URL or
    // ordinary route entry cannot request microphone permission by itself.
    if (!widget.cloudVoice && prefix.isEmpty &&
        (widget.launchRequest?.consume() ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            _voiceService != null &&
            _voiceService is! LiveKitVoiceService &&
            _wakeCoordinator?.pending == null &&
            !_isStarting && !_isListening) {
          unawaited(_toggleListening());
        }
      });
    }
    if (prefix.isNotEmpty || widget.compose == 'chat') {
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
    _controller ??= context.read<NimmyController>();
    if (_initializing || _voiceService != null) return;
    final shared = context.read<VoiceGateway>();
    if (widget.cloudVoice && shared is! LiveKitVoiceService) {
      final config = context.read<AppConfig>();
      if (!config.hasSecureAiEndpoint || config.usesChatOnlyGateway ||
          !context.read<AuthService>().isAuthenticated) {
        _transportNotice = 'LiveKit needs a signed-in voice backend. Use Gemini natural voice or text.';
        _voiceService = shared;
        _bindWakeWord();
        return;
      }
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
    _wakeWordService ??= context.read<WakeWordService>();
    WakeActivationCoordinator? coordinator;
    try {
      coordinator = context.read<WakeActivationCoordinator>();
    } on ProviderNotFoundException {
      // Isolated/manual Voice surfaces have no automatic wake activation.
    }
    if (!identical(coordinator, _wakeCoordinator)) {
      _wakeCoordinator?.removeListener(_scheduleWakeActivation);
      _wakeCoordinator = coordinator;
      _wakeCoordinator?.addListener(_scheduleWakeActivation);
    }
    _scheduleWakeActivation();
  }

  void _scheduleWakeActivation() {
    if (!mounted ||
        _wakeActivationScheduled ||
        _wakeCoordinator?.pending == null ||
        _voiceService == null) {
      return;
    }
    _wakeActivationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _wakeActivationScheduled = false;
      if (!mounted) return;
      final coordinator = _wakeCoordinator;
      final token = coordinator?.consumeActivation(
        canCapture:
            !widget.cloudVoice &&
            _voiceService is! LiveKitVoiceService &&
            !_initializing &&
            !_isListening &&
            !_isStarting &&
            !_isSpeaking &&
            !_isStoppingCapture &&
            _controller?.isBusy == false &&
            _controller?.sessionActive == true,
        surfaceIsCurrent: ModalRoute.of(context)?.isCurrent == true,
      );
      if (token == null || coordinator == null) return;
      unawaited(
        _captureCommand(wakeActivation: token)
            .whenComplete(() => coordinator.completeActivation(token)),
      );
    });
    // A reduced-motion/idle Voice page may have no ticker scheduling a frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (state == AppLifecycleState.inactive && _permissionDialog != null &&
          _permissionDialog == _captureGeneration &&
          context.read<OwnerLockService?>()?.phoneOnly == true) {
        // The grant is pending; no audio has been acquired. Preserve only
        // this button tap. Hidden/paused always invalidate it.
        _coveredPermission = _permissionDialog;
      } else {
        unawaited(_cancelCapture(resumeWake: false));
      }
      unawaited(_cancelPlayback(resumeWake: false));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _captureGeneration++;
    _playbackGeneration++;
    _playbackMeter?.cancel();
    _captureDeadline?.cancel();
    final owned = _ownedInteractionGeneration;
    if (owned != null) {
      _controller?.cancelActiveInteraction(
        notify: false,
        expectedGeneration: owned,
      );
    }
    unawaited(
      _cancelCapture(update: false, resumeWake: false).whenComplete(() async {
        await _cancelPlayback(update: false, resumeWake: false);
        if (_ownsGateway) await _voiceService?.shutdown();
        // Shared gateways belong to bootstrap; do not close a newer surface's session.
        // A dismissed Voice surface must not leave the app-wide wake engine
        // paused. The service still checks owner/foreground, consent and leases.
        await _wakeWordService?.recoverIgnoredDetection();
      }),
    );
    _wakeCoordinator?.removeListener(_scheduleWakeActivation);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<bool> _cancelCapture({
    bool update = true,
    bool resumeWake = true,
  }) async {
    final cancellation = ++_captureGeneration;
    final audioOwner = _captureAudioOwner;
    _captureDeadline?.cancel();
    _captureDeadline = null;
    if (mounted && update) {
      setState(() {
        _isStarting = false;
        _isListening = false;
        _isStoppingCapture = true;
        _level = null;
      });
    }
    final start = _pendingStart;
    if (start != null) {
      try {
        await start;
      } catch (_) {
        /* Cleanup retains ownership. */
      }
    }
    final wake = _wakeWordService;
    if (audioOwner != null && (wake?.audioOwnedBy(audioOwner) ?? false)) {
      try {
        await _voiceService?.cancelListening();
      } catch (_) {
        if (mounted && update && cancellation == _captureGeneration) {
          setState(() {
            _isStoppingCapture = false;
            _isListening = true;
          });
          _controller?.setOrbState(
            NimmyOrbState.error,
            message: 'Microphone stop was not confirmed. Tap Cancel capture to retry.',
          );
        }
        return false;
      }
      await wake?.releaseAudio(audioOwner, resumeWake: resumeWake);
    }
    if (identical(_captureAudioOwner, audioOwner)) _captureAudioOwner = null;
    if (mounted && update && cancellation == _captureGeneration) {
      setState(() {
        _isStarting = false;
        _isListening = false;
        _isStoppingCapture = false;
        _level = null;
      });
    }
    return true;
  }

  Future<bool> _cancelPlayback({
    bool update = true,
    bool resumeWake = true,
  }) async {
    _controller?.personalAi?.stopVoice();
    final cancellation = ++_playbackGeneration;
    _playbackMeter?.cancel();
    _playbackMeter = null;
    final audioOwner = _playbackAudioOwner;
    if (audioOwner != null &&
        (_wakeWordService?.audioOwnedBy(audioOwner) ?? false)) {
      bool stopped;
      try {
        stopped = await _voiceService?.stopSpeaking() ?? false;
      } catch (_) {
        stopped = false;
      }
      if (!stopped) {
        _failedAudioStops.add(audioOwner);
        if (mounted && update && cancellation == _playbackGeneration) {
          setState(() => _isSpeaking = true);
          _controller?.setOrbState(
            NimmyOrbState.error,
            message: 'Voice stop was not confirmed. Tap Stop current interaction to retry.',
          );
        }
        return false;
      }
      _failedAudioStops.remove(audioOwner);
      await _wakeWordService?.releaseAudio(audioOwner, resumeWake: resumeWake);
    }
    if (identical(_playbackAudioOwner, audioOwner)) _playbackAudioOwner = null;
    if (mounted && update && cancellation == _playbackGeneration) {
      setState(() {
        _isSpeaking = false;
        _level = null;
      });
    }
    return true;
  }

  Future<void> _captureCommand({WakeActivationToken? wakeActivation}) async {
    final voice = _voiceService;
    final controller = _controller;
    final wake = _wakeWordService;
    if (voice == null ||
        controller == null ||
        wake == null ||
        !controller.sessionActive ||
        controller.isBusy ||
        _isStarting ||
        _isStoppingCapture ||
        _isListening) {
      return;
    }
    if (wakeActivation != null &&
        _wakeCoordinator?.isActivationCurrent(wakeActivation) != true) {
      return;
    }
    final capture = ++_captureGeneration;
    final audioOwner = Object();
    _captureAudioOwner = audioOwner;
    final owner = controller.sessionGeneration;
    final interaction = controller.interactionGeneration;
    _finalTranscriptHandled = false;
    _levels.reset();
    setState(() {
      _isStarting = true;
      _level = null;
    });
    _captureDeadline = Timer(const Duration(seconds: 10), () {
      if (!_captureCurrent(capture, owner, interaction) || !_isStarting) return;
      controller.setOrbState(
        NimmyOrbState.error,
        message:
            'Microphone startup timed out. You can type while audio stops.',
      );
      unawaited(_cancelCapture(resumeWake: false));
    });
    final acquired = await wake.acquireAudio(audioOwner);
    if (!_captureCurrent(capture, owner, interaction) ||
        (wakeActivation != null &&
            _wakeCoordinator?.isActivationCurrent(wakeActivation) != true)) {
      await wake.releaseAudio(audioOwner, resumeWake: false);
      if (mounted && capture == _captureGeneration) {
        setState(() => _isStarting = false);
      }
      return;
    }
    if (!acquired) {
      _captureDeadline?.cancel();
      setState(() => _isStarting = false);
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Microphone handoff was not confirmed. Stop other audio or use text.',
      );
      return;
    }
    final config = _preferences;
    configureDeviceSpeech(
      voice,
      language: config.language.name,
      volume: config.voiceVolume,
    );
    final pending = Future<VoiceCaptureStartResult>.microtask(() {
      if (!_captureCurrent(capture, owner, interaction) ||
          (wakeActivation != null &&
              _wakeCoordinator?.isActivationCurrent(wakeActivation) != true)) {
        return const VoiceCaptureStartResult(VoiceCaptureStartStatus.failed);
      }
      return voice.startCommandCapture(
        onDevice: wakeActivation != null,
        onTranscript: (text, isFinal) {
          if (!_captureCurrent(capture, owner, interaction)) return;
          setState(() {
            _textController.text = text;
            _textController.selection = TextSelection.collapsed(
              offset: text.length,
            );
          });
          if (isFinal && !_finalTranscriptHandled) {
            _finalTranscriptHandled = true;
            unawaited(
              _finishCapture(
                text,
                capture: capture,
                owner: owner,
                interaction: interaction,
              ),
            );
          }
        },
        onError: (error) {
          if (!_captureCurrent(capture, owner, interaction)) return;
          controller.setOrbState(NimmyOrbState.error, message: error.message);
          unawaited(_cancelCapture());
        },
        onStatus: (_) {},
        onSoundLevel: (sample) {
          if (!_captureCurrent(capture, owner, interaction)) return;
          final level = _levels.add(sample);
          if (level != null) setState(() => _level = level);
        },
      );
    });
    _pendingStart = pending;
    final VoiceCaptureStartResult result;
    try {
      result = await pending;
    } catch (_) {
      if (identical(_pendingStart, pending)) _pendingStart = null;
      if (_captureCurrent(capture, owner, interaction)) {
        controller.setOrbState(
          NimmyOrbState.error,
          message: 'Speech capture failed to start. You can type instead.',
        );
        await _cancelCapture();
      }
      return;
    }
    if (identical(_pendingStart, pending)) _pendingStart = null;
    if (wakeActivation != null &&
        _wakeCoordinator?.isActivationCurrent(wakeActivation) != true) {
      await _cancelCapture(resumeWake: false);
      return;
    }
    if (!_captureCurrent(capture, owner, interaction)) return;
    _captureDeadline?.cancel();
    setState(() {
      _isStarting = false;
      _isListening = result.started;
    });
    if (!result.started) {
      controller.setOrbState(
        NimmyOrbState.error,
        message:
            result.error?.message ??
            'Speech recognition is unavailable. You can type instead.',
      );
      await _cancelCapture();
      return;
    }
    controller.setOrbState(NimmyOrbState.listening, message: 'Listening…');
    _captureDeadline = Timer(const Duration(seconds: 20), () {
      if (!_captureCurrent(capture, owner, interaction)) return;
      controller.setOrbState(
        NimmyOrbState.idle,
        message: 'Listening ended. Tap the microphone to try again.',
      );
      unawaited(_cancelCapture());
    });
  }

  Future<void> _finishCapture(
    String text, {
    required int capture,
    required int owner,
    required int interaction,
  }) async {
    if (!_captureCurrent(capture, owner, interaction)) return;
    final start = _pendingStart;
    if (start != null) {
      try {
        await start;
      } catch (_) {
        return;
      }
    }
    if (!_captureCurrent(capture, owner, interaction)) return;
    final completion = ++_captureGeneration;
    setState(() => _isStoppingCapture = true);
    final audioOwner = _captureAudioOwner;
    _captureDeadline?.cancel();
    try {
      await _voiceService?.stopListening();
    } catch (_) {
      await _cancelCapture(resumeWake: false);
      return;
    }
    if (audioOwner != null) {
      await _wakeWordService?.releaseAudio(audioOwner, resumeWake: false);
      if (identical(_captureAudioOwner, audioOwner)) _captureAudioOwner = null;
    }
    if (!mounted ||
        completion != _captureGeneration ||
        !_controller!.sessionActive ||
        owner != _controller!.sessionGeneration ||
        interaction != _controller!.interactionGeneration) {
      return;
    }
    setState(() {
      _isStarting = false;
      _isListening = false;
      _isStoppingCapture = false;
      _level = null;
    });
    await _submit(text, source: InteractionSource.voice);
    if (mounted) await _wakeWordService?.resume();
  }

  Future<void> _toggleListening() async {
    if (_isStoppingCapture) return;
    if (_isListening || _isStarting) {
      if (!await _cancelCapture()) return;
      _controller?.setOrbState(
        NimmyOrbState.idle,
        message: 'Capture cancelled. Nothing was submitted; you can edit the transcript.',
      );
      return;
    }
    if (_isSpeaking) await _stopInteraction();
    if (!mounted || _isSpeaking) return;
    final controller = _controller!;
    final owner = controller.sessionGeneration;
    final interaction = controller.interactionGeneration;
    final permissionRequest = ++_captureGeneration;
    setState(() => _isStarting = true);
    final access = context.read<OwnerLockService?>();
    final route = ModalRoute.of(context);
    bool current() => mounted && permissionRequest == _captureGeneration &&
        controller.sessionActive && owner == controller.sessionGeneration &&
        route?.isCurrent != false &&
        (interaction == controller.interactionGeneration ||
            (_coveredPermission == permissionRequest &&
                controller.interactionGeneration == interaction + 1));
    final NimmyPermissionStatus permission;
    _permissionDialog = permissionRequest;
    try {
      permission = await context.read<PermissionService>().request(
        NimmyPermission.microphone,
      );
      if (!await microphoneAdmitted(access, current)) {
        if (current()) {
          controller.setOrbState(NimmyOrbState.idle,
              message: 'Return to Nimmy and tap Start listening.');
        }
        return;
      }
    } catch (_) {
      if (current()) {
        controller.setOrbState(
          NimmyOrbState.error,
          message: 'Microphone permission could not be checked. You can type instead.',
        );
      }
      return;
    } finally {
      if (_permissionDialog == permissionRequest) _permissionDialog = null;
      if (mounted && permissionRequest == _captureGeneration) {
        setState(() => _isStarting = false);
      }
    }
    if (!current()) return;
    if (permission != NimmyPermissionStatus.allowed) {
      controller.setOrbState(
        NimmyOrbState.error,
        message: 'Microphone access is off. You can type instead or enable it in Permissions.',
      );
      return;
    }
    await _captureCommand();
  }

  Future<void> _stopInteraction() async {
    final revocation = _controller?.cancelPending(reason: 'user_stop');
    final captureStopped = await _cancelCapture(resumeWake: false);
    final playbackStopped = await _cancelPlayback(resumeWake: false);
    await revocation;
    if (!mounted || !captureStopped || !playbackStopped) return;
    await _wakeWordService?.resume();
  }

  Future<void> _speak(
    String text, {
    NimmyOrbState after = NimmyOrbState.idle,
  }) async {
    final voice = _voiceService;
    final controller = _controller!;
    final config = _preferences;
    if (voice == null || !config.voiceTtsEnabled || !controller.sessionActive) {
      return;
    }
    if (voice is VoiceService) {
      final turns = controller.conversationHistory;
      if (turns.isEmpty || turns.last.intent != 'personal_ai_conversation' ||
          turns.last.isError || turns.last.text != text ||
          controller.personalAi?.hasVoiceReply(text) != true) {
        return;
      }
    }
    final existingOwner = _playbackAudioOwner;
    if (existingOwner != null &&
        (_wakeWordService?.audioOwnedBy(existingOwner) ?? false)) {
      controller.setOrbState(
        after,
        message:
            '$text Voice output is still busy; use Stop current interaction if needed.',
      );
      return;
    }
    final playback = ++_playbackGeneration;
    final audioOwner = Object();
    _playbackAudioOwner = audioOwner;
    final owner = controller.sessionGeneration;
    final interaction = controller.interactionGeneration;
    if (!await _wakeWordService!.acquireAudio(audioOwner)) {
      if (identical(_playbackAudioOwner, audioOwner)) _playbackAudioOwner = null;
      if (mounted && playback == _playbackGeneration &&
          controller.sessionActive && owner == controller.sessionGeneration &&
          interaction == controller.interactionGeneration) {
        controller.setOrbState(after, message:
            '$text Voice playback is unavailable while another audio session is active.');
      }
      return;
    }
    if (!mounted ||
        playback != _playbackGeneration ||
        !controller.sessionActive ||
        owner != controller.sessionGeneration ||
        interaction != controller.interactionGeneration) {
      await _wakeWordService?.releaseAudio(audioOwner, resumeWake: false);
      return;
    }
    configureDeviceSpeech(
      voice,
      language: config.language.name,
      volume: config.voiceVolume,
    );
    setState(() {
      _isSpeaking = true;
      _level = null;
    });
    controller.setOrbState(voice is VoiceService
        ? NimmyOrbState.understanding : NimmyOrbState.speaking);
    bool spoken;
    try {
      if (voice is VoiceService) {
        bool current() => mounted && playback == _playbackGeneration &&
            controller.sessionActive && owner == controller.sessionGeneration &&
            interaction == controller.interactionGeneration;
        final wav = await controller.personalAi?.renderReply(text, current: current);
        if (wav == null || !current()) {
          spoken = false;
        } else {
          const bridge = MethodChannel('ai.nimmy.nimmy/bridge');
          controller.setOrbState(NimmyOrbState.speaking);
          final envelope = NaturalVoiceEnvelope.parse(wav);
          final playbackResult = bridge.invokeMethod<bool>('playNaturalVoice', {
            'wav': wav, 'volume': config.voiceVolume.clamp(0.0, 1.0),
          });
          Timer? meter;
          var waiting = false;
          if (envelope != null) {
            meter = Timer.periodic(const Duration(milliseconds: 80), (_) async {
              if (!current() || waiting) return;
              waiting = true;
              try {
                final position = await bridge.invokeMethod<int>('naturalVoicePosition');
                if (current() && _isSpeaking) {
                  final level = position == null ? null : envelope.levelAt(position);
                  if (_level != level) setState(() => _level = level);
                }
              } catch (_) {
                // Missing clock or unsupported platform: no invented mouth motion.
                if (current() && _level != null) setState(() => _level = null);
              } finally {
                waiting = false;
              }
            });
            _playbackMeter = meter;
          }
          try {
            spoken = await playbackResult.timeout(const Duration(seconds: 90)) ?? false;
          } finally {
            meter?.cancel();
            if (identical(_playbackMeter, meter)) _playbackMeter = null;
          }
        }
      } else {
        spoken = await voice.speak(text).timeout(const Duration(seconds: 90));
      }
    } on TimeoutException {
      // Do not release the lease until playback stop is acknowledged.
      if (mounted && playback == _playbackGeneration) {
        final stopped = await _cancelPlayback();
        if (stopped && mounted && controller.sessionActive &&
            owner == controller.sessionGeneration &&
            interaction == controller.interactionGeneration) {
          controller.setOrbState(after, message: '$text Voice playback timed out.');
        }
      }
      return;
    } catch (_) {
      spoken = false;
    }
    if (mounted &&
        playback == _playbackGeneration &&
        controller.sessionActive &&
        owner == controller.sessionGeneration) {
      setState(() => _isSpeaking = false);
      if (interaction == controller.interactionGeneration) {
        controller.setOrbState(
          after,
          message: spoken
              ? text
              : voice is VoiceService
              ? '$text\n\nAudio unavailable. Check Gemini natural voice in AI connections and your speech quota.'
              : '$text Voice playback did not complete; the text above is the result.',
        );
      }
    }
    if (_failedAudioStops.contains(audioOwner)) return;
    await _wakeWordService?.releaseAudio(
      audioOwner,
      resumeWake:
          mounted &&
          controller.sessionActive &&
          playback == _playbackGeneration,
    );
    if (identical(_playbackAudioOwner, audioOwner)) _playbackAudioOwner = null;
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
    final owner = controller.sessionGeneration;
    if (!controller.sessionActive) return;
    if (_phraseParser.isCancellation(text) || _phraseParser.isNegative(text)) {
      await _stopInteraction();
      return;
    }
    if (_phraseParser.isAffirmative(text)) {
      controller.setOrbState(
        NimmyOrbState.idle,
        message: 'Use the confirmation microphone inside the current review, or its buttons.',
      );
      return;
    }
    final mission = RegExp(
      r'^(?:create (?:a )?mission|new mission|mission banao|mission bana do|mission)\s*[:,-]?\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(text);
    if (mission != null) {
      await context.push(
        Uri(
          path: '/missions',
          queryParameters: {'draft': mission.group(1)!},
        ).toString(),
      );
      return;
    }
    final submission = controller.submitCommand(text, source: source);
    _ownedInteractionGeneration = controller.interactionGeneration;
    await submission;
    if (!mounted ||
        !controller.sessionActive ||
        owner != controller.sessionGeneration ||
        _ownedInteractionGeneration != controller.interactionGeneration) {
      return;
    }
    if (controller.pendingProposal == null) {
      if (controller.assistantMessage.isNotEmpty &&
          (source == InteractionSource.voice || _voiceService is! LiveKitVoiceService)) {
        await _speak(controller.assistantMessage);
      }
      return;
    }
    final proposal = controller.pendingProposal!;
    CreateReminderInput? reviewed;
    final ConfirmationDecision? decision;
    if (proposal.input case final CreateReminderInput input) {
      reviewed = await Navigator.push<CreateReminderInput>(
        context,
        MaterialPageRoute(
          builder: (_) => ReminderReview(
            input: input,
            voiceApprovalBuilder: _voiceService == null
                ? null
                : (reviewContext, reviewedInput, isCurrentReview) =>
                      VoiceApprovalControl(
                        key: ValueKey(jsonEncode(reviewedInput.toJson())),
                        proposal: proposal,
                        reviewIsCurrent: isCurrentReview,
                        voice: _voiceService!,
                        onDecision: (value) => Navigator.pop(
                          reviewContext,
                          value == SpokenApprovalDecision.confirm
                              ? reviewedInput
                              : null,
                        ),
                      ),
          ),
        ),
      );
      decision = reviewed == null
          ? ConfirmationDecision.cancel
          : ConfirmationDecision.confirm;
    } else {
      decision = await showNimmyConfirmationSheet(
        context,
        proposal,
        voiceApprovalBuilder: _voiceService == null
            ? null
            : (reviewContext) => VoiceApprovalControl(
                key: ValueKey(proposal.requestId),
                proposal: proposal,
                voice: _voiceService!,
                onDecision: (value) => Navigator.pop(
                  reviewContext,
                  value == SpokenApprovalDecision.confirm
                      ? ConfirmationDecision.confirm
                      : ConfirmationDecision.cancel,
                ),
              ),
      );
    }
    if (!mounted ||
        !controller.sessionActive ||
        owner != controller.sessionGeneration ||
        !identical(controller.pendingProposal, proposal)) {
      return;
    }
    switch (decision) {
      case ConfirmationDecision.confirm:
        final execution = controller.confirmPending(
          expectedProposal: proposal,
          reviewedReminder: reviewed,
        );
        _ownedInteractionGeneration = controller.interactionGeneration;
        final result = await execution;
        if (!mounted ||
            result == null ||
            owner != controller.sessionGeneration) {
          return;
        }
        if (result.success) {
          await _speak(
            [
              result.message,
              if (result.warning != null) result.warning!,
            ].join(' '),
            after: NimmyOrbState.success,
          );
        }
        break;
      case ConfirmationDecision.edit:
        await controller.cancelPending(
          reason: 'user_requested_edit',
          expectedProposal: proposal,
        );
        if (!mounted) return;
        setState(() => _typing = true);
        _textController.text = proposal.originalText;
        _textController.selection = TextSelection.collapsed(
          offset: _textController.text.length,
        );
        _focusNode.requestFocus();
        break;
      case ConfirmationDecision.cancel || null:
        await controller.cancelPending(expectedProposal: proposal);
        break;
    }
    if (mounted &&
        controller.sessionActive &&
        owner == controller.sessionGeneration) {
      await _wakeWordService?.resume();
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
    final name = context.watch<CompanionSettingsController?>()?.config.assistantName ??
        NimmyCompanionConfig.defaultAssistantName;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFBFA4FF),
      brightness: Brightness.dark,
      surface: const Color(0xFF131124),
    );
    final voiceTheme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF131124),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF131124),
        foregroundColor: Color(0xFFE9F8F6),
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF29243F),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    );
    return Theme(
      data: voiceTheme,
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => context.pop(),
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (route) => context.push(route),
              itemBuilder: (_) => const [
                PopupMenuItem(value: '/companion', child: Text('3D companion')),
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
              Text(
                _transportNotice ?? (_initializing ? 'Preparing voice…' :
                    _voiceService is LiveKitVoiceService
                    ? 'Cloud voice · LiveKit'
                    : 'Phone mic · Gemini natural voice or text'),
                textAlign: TextAlign.center,
                style: voiceTheme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: NimmyOrbWidget(
                  size: 220,
                  auroraBloom: true,
                  state: controller.orbState,
                  audioLevel: (_isListening || _isSpeaking) ? _level : null,
                ),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  _isStarting
                      ? 'Preparing microphone…'
                      : _isListening
                      ? 'Listening…'
                      : controller.assistantMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    height: 1.4,
                    color: Color(0xFFE9F8F6),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (_typing || _textController.text.isNotEmpty)
                TextField(
                  controller: _textController,
                  focusNode: _focusNode,
                  autofocus: _typing,
                  readOnly: _isListening || _isStarting,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF29243F),
                    hintText: 'Type your request',
                    suffixIcon: IconButton(
                      tooltip: 'Send',
                      icon: const Icon(Icons.send),
                      onPressed:
                          controller.isBusy || _isListening || _isStarting
                          ? null
                          : () => _submit(_textController.text),
                    ),
                  ),
                ),
              if (controller.warning != null) Text(controller.warning!),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed:
                    (controller.isBusy && !_isListening && !_isStarting) ||
                        _initializing ||
                        _isStoppingCapture
                    ? null
                    : _toggleListening,
                icon: Icon(
                  _isListening || _isStarting ? Icons.stop : Icons.mic_none,
                ),
                label: Text(
                  _isStoppingCapture
                      ? 'Stopping microphone…'
                      : _isStarting
                      ? 'Cancel microphone startup'
                      : _isListening
                      ? 'Cancel capture'
                      : 'Start listening',
                ),
              ),
              OutlinedButton.icon(
                onPressed: controller.isBusy || _isSpeaking || _isListening ||
                        _isStarting || _isStoppingCapture || _initializing
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => const LiveCall(),
                      )),
                icon: const Icon(Icons.graphic_eq),
                label: const Text('Live call · Aoede'),
              ),
              if (controller.isBusy || _isSpeaking)
                OutlinedButton.icon(
                  onPressed: _stopInteraction,
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop current interaction'),
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  if (_isListening || _isStarting) await _cancelCapture();
                  if (!mounted) return;
                  setState(() => _typing = true);
                  _focusNode.requestFocus();
                },
                icon: const Icon(Icons.keyboard),
                label: const Text('Type instead'),
              ),
              for (final turn in controller.conversationHistory.reversed)
                Card(
                  color: const Color(0xFF102229),
                  elevation: 0,
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: ListTile(
                    title: Text(turn.text),
                    subtitle: turn.role == 'user'
                        ? null
                        : TextButton(
                            onPressed: () => _openCorrectionDialog(turn.text),
                            child: const Text('Correct Nimmy'),
                          ),
                  ),
                ),
              const SizedBox(height: 16),
              const AiConnectionEntry(),
            ],
          ),
        ),
      ),
    );
  }
}
