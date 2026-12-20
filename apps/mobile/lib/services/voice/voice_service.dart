import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/native/nimmy_bridge.dart';
import '../../models/voice_interaction_state.dart';

typedef TranscriptCallback = void Function(String text, bool isFinal);
typedef VoiceCaptureErrorCallback = void Function(VoiceCaptureError error);
typedef VoiceCaptureStatusCallback = void Function(String status);
typedef VoiceSoundLevelCallback = void Function(double level);

class VoiceCaptureError {
  const VoiceCaptureError({
    required this.code,
    required this.message,
    required this.permanent,
  });

  final VoiceFailureCode code;
  final String message;
  final bool permanent;
}

enum VoiceCaptureStartStatus { started, unavailable, alreadyListening, failed }

class VoiceCaptureStartResult {
  const VoiceCaptureStartResult(this.status, {this.error});

  final VoiceCaptureStartStatus status;
  final VoiceCaptureError? error;

  bool get started => status == VoiceCaptureStartStatus.started;
}

abstract interface class VoiceGateway {
  bool get isListening;

  Future<VoiceCaptureStartResult> startCommandCapture({
    required TranscriptCallback onTranscript,
    required VoiceCaptureErrorCallback onError,
    required VoiceCaptureStatusCallback onStatus,
    VoiceSoundLevelCallback? onSoundLevel,
    bool onDevice,
    Duration listenFor,
    Duration pauseFor,
  });

  Future<void> stopListening();

  Future<void> cancelListening();

  Future<bool> speak(String text);

  /// Stops active speech, or succeeds without opening a session if already idle.
  /// For a remote transport, true means the stop request was sent, not that
  /// remote playback has acknowledged completion.
  Future<bool> stopSpeaking();

  /// Releases microphone and transport resources. Safe to call more than once.
  Future<void> shutdown();
}

class VoiceService implements VoiceGateway {
  VoiceService({SpeechToText? speech}) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;
  bool _initialized = false;
  String _localeId = 'en_IN';
  double _volume = 0.85;
  static const _command = MethodChannel('ai.nimmy.nimmy/offline_command');
  int _sequence = 0;
  bool _usePack = false, _capturingPack = false;
  Future<void>? _stoppingPack;

  void configureSpeech({
    required String localeId,
    required double volume,
    bool usePack = false,
  }) {
    _usePack = usePack;
    _localeId = localeId;
    _volume = volume.clamp(0.0, 1.0);
  }

  VoiceCaptureErrorCallback? _onError;
  VoiceCaptureStatusCallback? _onStatus;

  @override
  bool get isListening => _capturingPack || _speech.isListening;

  Future<VoiceCaptureStartResult> _listenOffline(
    TranscriptCallback onTranscript,
    VoiceCaptureErrorCallback onError,
    VoiceSoundLevelCallback? onLevel,
  ) async {
    final id = ++_sequence;
    _capturingPack = true;
    _command.setMethodCallHandler((call) async {
      final data = call.arguments;
      if (!_capturingPack ||
          id != _sequence ||
          data is! Map ||
          data['id'] != id) {
        return;
      }
      if (call.method == 'level' && data['rms'] is num) {
        onLevel?.call((data['rms'] as num).toDouble());
      } else if (call.method == 'final') {
        final text = data['text'];
        if (text is String && text.trim().isNotEmpty) {
          onTranscript(text, true);
        } else {
          onError(
            const VoiceCaptureError(
              code: VoiceFailureCode.noSpeech,
              message:
                  'I missed that. Say “Hey Nimmy” and speak after the beep.',
              permanent: false,
            ),
          );
        }
      }
    });
    try {
      if (await _command.invokeMethod<bool>('listen', {'id': id}) == true &&
          id == _sequence &&
          _capturingPack) {
        return const VoiceCaptureStartResult(VoiceCaptureStartStatus.started);
      }
    } on PlatformException {
      // A revoked command must not be retried via a different recognizer.
    } on MissingPluginException {
      // Only the Android runtime supplies the offline channel.
    }
    if (id == _sequence) {
      _capturingPack = false;
      _command.setMethodCallHandler(null);
    }
    return const VoiceCaptureStartResult(VoiceCaptureStartStatus.failed);
  }

  Future<void> _stopOffline() async {
    ++_sequence;
    _command.setMethodCallHandler(null);
    try {
      if (await _command.invokeMethod<bool>('cancel') != true) {
        throw StateError('Command microphone release unconfirmed');
      }
      _capturingPack = false;
    } finally {
      _stoppingPack = null;
    }
  }

  Future<bool> initialize() async {
    if (_initialized) return true;
    _initialized = await _speech.initialize(
      onError: _handleSpeechError,
      onStatus: (status) => _onStatus?.call(status),
    );
    return _initialized;
  }

  @override
  Future<VoiceCaptureStartResult> startCommandCapture({
    required TranscriptCallback onTranscript,
    required VoiceCaptureErrorCallback onError,
    required VoiceCaptureStatusCallback onStatus,
    VoiceSoundLevelCallback? onSoundLevel,
    bool onDevice = false,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 2),
  }) async {
    if (isListening) {
      return const VoiceCaptureStartResult(
        VoiceCaptureStartStatus.alreadyListening,
      );
    }

    if (onDevice && _usePack) {
      return _listenOffline(onTranscript, onError, onSoundLevel);
    }
    _onError = onError;
    _onStatus = onStatus;
    final ready = await initialize();
    if (!ready) {
      return const VoiceCaptureStartResult(
        VoiceCaptureStartStatus.unavailable,
        error: VoiceCaptureError(
          code: VoiceFailureCode.micUnavailable,
          message: 'Speech recognition is unavailable on this device.',
          permanent: true,
        ),
      );
    }

    try {
      await _speech.listen(
        onResult: (SpeechRecognitionResult result) {
          onTranscript(result.recognizedWords, result.finalResult);
        },
        onSoundLevelChange: onSoundLevel,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          onDevice: onDevice,
          listenMode: ListenMode.dictation,
          localeId: _localeId,
          listenFor: listenFor,
          pauseFor: pauseFor,
        ),
      );
      return const VoiceCaptureStartResult(VoiceCaptureStartStatus.started);
    } catch (error) {
      final failure = VoiceCaptureError(
        code: VoiceFailureCode.sttFailed,
        message: 'Speech recognition could not start.',
        permanent: false,
      );
      onError(failure);
      return VoiceCaptureStartResult(
        VoiceCaptureStartStatus.failed,
        error: failure,
      );
    }
  }

  /// Compatibility wrapper for existing tap-to-talk callers.
  Future<bool> startListening(TranscriptCallback onTranscript) async {
    final result = await startCommandCapture(
      onTranscript: onTranscript,
      onError: (_) {},
      onStatus: (_) {},
    );
    return result.started;
  }

  @override
  Future<void> stopListening() =>
      _capturingPack ? (_stoppingPack ??= _stopOffline()) : _speech.stop();

  @override
  Future<void> cancelListening() =>
      _capturingPack ? (_stoppingPack ??= _stopOffline()) : _speech.cancel();

  @override
  Future<bool> speak(String text) => NimmyNativeBridge.speak(
    text,
    localeId: _localeId.replaceAll('_', '-'),
    volume: _volume,
  );

  @override
  Future<bool> stopSpeaking() => NimmyNativeBridge.stopSpeaking();

  @override
  Future<void> shutdown() async {
    if (isListening) {
      await cancelListening();
    }
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    final normalized = error.errorMsg.toLowerCase();
    final code = switch (normalized) {
      String value when value.contains('permission') =>
        VoiceFailureCode.micPermissionDenied,
      String value when value.contains('network') =>
        VoiceFailureCode.networkError,
      String value when value.contains('timeout') =>
        VoiceFailureCode.sttTimeout,
      String value
          when value.contains('no_match') || value.contains('no speech') =>
        VoiceFailureCode.noSpeech,
      String value when value.contains('busy') || value.contains('audio') =>
        VoiceFailureCode.micUnavailable,
      _ => VoiceFailureCode.sttFailed,
    };
    _onError?.call(
      VoiceCaptureError(
        code: code,
        message: error.errorMsg,
        permanent: error.permanent,
      ),
    );
  }
}

/// Device preferences do not pretend to reconfigure a server-managed cloud voice.
bool configureDeviceSpeech(
  VoiceGateway voice, {
  required String language,
  required double volume,
  bool usePack = false,
}) {
  if (voice is! VoiceService) return false;
  voice.configureSpeech(
    localeId: language == 'english' ? 'en_IN' : 'hi_IN',
    usePack: usePack,
    volume: volume,
  );
  return true;
}
