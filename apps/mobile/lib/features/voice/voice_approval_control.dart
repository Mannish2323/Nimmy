import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/state/companion_settings_controller.dart';
import '../../models/companion_config.dart';
import '../../models/tool_action.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/voice_approval_session.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/wake_word_service.dart';

class VoiceApprovalControl extends StatefulWidget {
  const VoiceApprovalControl({
    super.key,
    required this.proposal,
    required this.voice,
    required this.onDecision,
    this.reviewIsCurrent,
  });
  final ToolProposal proposal;
  final VoiceGateway voice;
  final ValueChanged<SpokenApprovalDecision> onDecision;
  final bool Function()? reviewIsCurrent;
  @override
  State<VoiceApprovalControl> createState() => _VoiceApprovalControlState();
}

class _VoiceApprovalControlState extends State<VoiceApprovalControl> {
  Object? _audioOwner;
  WakeWordService? _wake;
  VoiceApprovalSession? _approval;
  int _capture = 0;
  bool _listening = false;
  bool _starting = false;
  bool _stopping = false;
  String? _message;
  Timer? _deadline;
  Future<VoiceCaptureStartResult>? _pendingStart;
  bool _current(int capture) => mounted && capture == _capture;
  Future<bool> _stop({bool update = true}) async {
    final cancellation = ++_capture;
    final audioOwner = _audioOwner;
    _approval?.cancel();
    _deadline?.cancel();
    _deadline = null;
    if (mounted && update) {
      setState(() {
        _starting = false;
        _listening = false;
        _stopping = true;
      });
    }
    final pending = _pendingStart;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        /* Cleanup retains the lease. */
      }
    }
    if (audioOwner != null && (_wake?.audioOwnedBy(audioOwner) ?? false)) {
      try {
        await widget.voice.cancelListening();
      } catch (_) {
        if (mounted && update && cancellation == _capture) {
          setState(() {
            _stopping = false;
            _listening = true;
            _message =
                'Microphone stop was not confirmed. Cancel voice approval to retry.';
          });
        }
        return false;
      }
      await _wake?.releaseAudio(audioOwner, resumeWake: false);
    }
    if (identical(_audioOwner, audioOwner)) _audioOwner = null;
    if (mounted && update && cancellation == _capture) {
      setState(() {
        _starting = false;
        _listening = false;
        _stopping = false;
      });
    }
    return true;
  }

  Future<void> _listen() async {
    if (_stopping) return;
    if (_starting || _listening) {
      await _stop();
      return;
    }
    final controller = context.read<NimmyController>();
    _wake = context.read<WakeWordService>();
    if (!controller.sessionActive ||
        !identical(controller.pendingProposal, widget.proposal)) {
      return;
    }
    NimmyCompanionConfig preferences;
    try {
      preferences = context.read<CompanionSettingsController>().config;
    } on ProviderNotFoundException {
      preferences = const NimmyCompanionConfig();
    }
    configureDeviceSpeech(
      widget.voice,
      language: preferences.language.name,
      volume: preferences.voiceVolume,
    );
    final capture = ++_capture;
    final audioOwner = Object();
    _audioOwner = audioOwner;
    final owner = controller.sessionGeneration;
    bool boundContext() =>
        _current(capture) &&
        controller.sessionActive &&
        owner == controller.sessionGeneration &&
        identical(controller.pendingProposal, widget.proposal) &&
        (widget.reviewIsCurrent?.call() ?? true) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    setState(() {
      _starting = true;
      _message = null;
    });
    _deadline = Timer(const Duration(seconds: 10), () {
      if (!_current(capture) || !_starting) return;
      _message =
          'Microphone startup timed out. Use the review buttons while audio stops.';
      unawaited(_stop());
    });
    try {
      final permission = await context.read<PermissionService>().request(
        NimmyPermission.microphone,
      );
      if (!boundContext()) {
        if (_current(capture)) await _stop();
        return;
      }
      if (permission != NimmyPermissionStatus.allowed) {
        setState(() {
          _starting = false;
          _message = 'Microphone access is off. Use the review buttons.';
          _deadline?.cancel();
        });
        return;
      }
      if (!await _wake!.acquireAudio(audioOwner)) {
        if (_current(capture)) {
          setState(() {
            _starting = false;
            _message =
                'Another audio session is active. Use the review buttons.';
            _deadline?.cancel();
          });
        }
        return;
      }
      if (!boundContext()) {
        await _wake?.releaseAudio(audioOwner, resumeWake: false);
        if (_current(capture)) await _stop();
        return;
      }
      _approval = VoiceApprovalSession(
        proposal: widget.proposal,
        ownerGeneration: owner,
      );
      final pending = Future<VoiceCaptureStartResult>.microtask(
        () => widget.voice.startCommandCapture(
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(seconds: 2),
          onTranscript: (text, isFinal) {
            if (!_current(capture) || !isFinal) return;
            final decision = _approval!.interpret(
              text,
              currentProposal: controller.pendingProposal,
              currentOwnerGeneration: controller.sessionGeneration,
            );
            unawaited(_finish(capture, owner, decision));
          },
          onError: (_) {
            if (!_current(capture)) return;
            _message =
                'Voice approval was not captured. Use the review buttons.';
            unawaited(_stop());
          },
          onStatus: (_) {},
        ),
      );
      _pendingStart = pending;
      final VoiceCaptureStartResult result;
      try {
        result = await pending;
      } catch (_) {
        if (identical(_pendingStart, pending)) _pendingStart = null;
        if (_current(capture)) {
          _message = 'Speech capture failed to start. Use the review buttons.';
          await _stop();
        }
        return;
      }
      if (identical(_pendingStart, pending)) _pendingStart = null;
      if (!_current(capture)) return;
      _deadline?.cancel();
      setState(() {
        _starting = false;
        _listening = result.started;
        if (!result.started) {
          _message = 'Speech capture is unavailable. Use the review buttons.';
        }
      });
      if (!result.started) {
        await _stop();
      } else {
        _deadline = Timer(const Duration(seconds: 12), () {
          if (!_current(capture)) return;
          _message = 'No approval received. Nothing was executed.';
          unawaited(_stop());
        });
      }
    } catch (_) {
      if (_current(capture)) {
        _message = 'Microphone access failed. Use the review buttons.';
        await _stop();
      }
    }
  }

  Future<void> _finish(
    int capture,
    int owner,
    SpokenApprovalDecision decision,
  ) async {
    if (!_current(capture)) return;
    final stopped = await _stop();
    if (!stopped ||
        !mounted ||
        _capture != capture + 1 ||
        !(widget.reviewIsCurrent?.call() ?? true) ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    if (decision == SpokenApprovalDecision.confirm ||
        decision == SpokenApprovalDecision.cancel) {
      final controller = context.read<NimmyController>();
      if (controller.sessionActive &&
          controller.sessionGeneration == owner &&
          identical(controller.pendingProposal, widget.proposal)) {
        widget.onDecision(decision);
      }
    } else {
      setState(
        () => _message = decision == SpokenApprovalDecision.stale
            ? 'This proposal changed. Review it again.'
            : 'Please say yes/haan or no/nahi, or use the review buttons.',
      );
    }
  }

  @override
  void dispose() {
    _capture++;
    _approval?.cancel();
    _deadline?.cancel();
    unawaited(_stop(update: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Review the details above, then confirm with a button or your voice.',
        ),
        OutlinedButton.icon(
          onPressed: _stopping ? null : _listen,
          icon: Icon(_listening || _starting ? Icons.stop : Icons.mic_none),
          label: Text(
            _stopping
                ? 'Stopping microphone…'
                : _starting
                ? 'Cancel microphone startup'
                : _listening
                ? 'Cancel voice approval'
                : 'Speak yes / no',
          ),
        ),
        if (_message != null) Text(_message!),
      ],
    ),
  );
}
