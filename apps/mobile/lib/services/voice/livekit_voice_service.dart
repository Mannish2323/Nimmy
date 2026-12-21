import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:uuid/uuid.dart';

import '../../core/logging/nimmy_logger.dart';
import '../../models/voice_interaction_state.dart';
import 'voice_protocol.dart';
import 'voice_service.dart';
import 'voice_token_client.dart';

/// LiveKit-backed implementation of [VoiceGateway].
///
/// The agent handles STT and TTS only. Final transcripts are passed to the
/// existing Nimmy intent → confirmation → ToolRegistry pipeline unchanged, and
/// the agent speaks only the exact response text the app provides.
class LiveKitVoiceService implements VoiceGateway {
  LiveKitVoiceService({
    required VoiceTokenSource tokenSource,
    lk.Room Function()? roomFactory,
    this.connectTimeout = const Duration(seconds: 15),
    this.speechTimeout = const Duration(seconds: 45),
    this.finalTranscriptGrace = const Duration(milliseconds: 1200),
  }) : _tokenSource = tokenSource,
       _roomFactory = roomFactory ?? (() => lk.Room());

  final VoiceTokenSource _tokenSource;
  final lk.Room Function() _roomFactory;
  final Duration connectTimeout;
  final Duration speechTimeout;
  final Duration finalTranscriptGrace;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _roomListener;
  Future<void>? _connecting;
  bool _connected = false;
  bool _disposed = false;
  int _generation = 0;
  int _captureGeneration = 0;
  int _speechGeneration = 0;
  bool _captureStarting = false;
  bool _speechStarting = false;
  int _captureCleanupCount = 0;
  Future<void>? _microphoneEnabling;
  lk.LocalParticipant? _microphoneLocal;
  Completer<void>? _ready;

  bool _isListening = false;
  bool _finalDelivered = false;
  String? _captureRequestId;
  String _partialTranscript = '';
  TranscriptCallback? _onTranscript;
  VoiceCaptureErrorCallback? _onError;
  VoiceCaptureStatusCallback? _onStatus;

  String? _speechRequestId;
  Completer<bool>? _speechDone;

  @override
  bool get isListening => _isListening;

  Future<bool> initialize() async {
    try {
      await _ensureConnected();
      return true;
    } on VoiceTokenException catch (error) {
      NimmyLogger.warn(
        'LiveKit voice initialization failed',
        category: LogCategory.voice,
        error: error,
      );
      return false;
    }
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
    if (_isListening || _captureStarting || _captureCleanupCount > 0) {
      return const VoiceCaptureStartResult(
        VoiceCaptureStartStatus.alreadyListening,
      );
    }

    _onTranscript = onTranscript;
    _onError = onError;
    _onStatus = onStatus;

    final generation = _generation;
    final capture = ++_captureGeneration;
    _captureStarting = true;
    bool current() =>
        !_disposed &&
        generation == _generation &&
        capture == _captureGeneration;
    const cancelled = VoiceCaptureStartResult(VoiceCaptureStartStatus.failed);
    try {
      await _ensureConnected();
      if (!current()) return cancelled;
      final local = _room?.localParticipant;
      if (local == null) throw StateError('Voice room disconnected');
      _microphoneLocal = local;
      final enabling = local.setMicrophoneEnabled(true).then<void>((_) {});
      _microphoneEnabling = enabling;
      try {
        await enabling;
      } finally {
        if (identical(_microphoneEnabling, enabling)) {
          _microphoneEnabling = null;
        }
      }
      if (!current()) {
        await local.setMicrophoneEnabled(false);
        return cancelled;
      }
    } on VoiceTokenException catch (error) {
      if (!current()) return cancelled;
      final failure = VoiceCaptureError(
        code: VoiceFailureCode.networkError,
        message: error.message,
        permanent: error.code == 'authentication_required',
      );
      onError(failure);
      return VoiceCaptureStartResult(
        VoiceCaptureStartStatus.failed,
        error: failure,
      );
    } catch (error) {
      if (!current()) return cancelled;
      final openingMic = _microphoneLocal != null;
      await _releaseMicrophone();
      if (!current()) return cancelled;
      NimmyLogger.warn(
        'LiveKit voice connection failed',
        category: LogCategory.voice,
        error: error,
      );
      final failure = VoiceCaptureError(
        code: openingMic
            ? VoiceFailureCode.micUnavailable
            : VoiceFailureCode.networkError,
        message: openingMic
            ? 'Check microphone permission and availability, then retry.'
            : 'Nimmy could not open the voice channel. Try again or type instead.',
        permanent: false,
      );
      onError(failure);
      return VoiceCaptureStartResult(
        VoiceCaptureStartStatus.failed,
        error: failure,
      );
    } finally {
      if (capture == _captureGeneration) _captureStarting = false;
    }
    if (!current()) return cancelled;
    _captureRequestId = const Uuid().v4();
    _partialTranscript = '';
    _finalDelivered = false;
    _isListening = true;
    final sent = await _publish(<String, Object?>{
      'type': VoiceClientMessage.captureStart,
      'request_id': _captureRequestId,
    }).timeout(connectTimeout, onTimeout: () => false);
    if (!current() || !_isListening) return cancelled;
    if (!sent) {
      await cancelListening();
      const error = VoiceCaptureError(
        code: VoiceFailureCode.networkError,
        message: 'Could not start cloud capture. Try again or type instead.',
        permanent: false,
      );
      onError(error);
      return const VoiceCaptureStartResult(
        VoiceCaptureStartStatus.failed,
        error: error,
      );
    }
    onStatus('listening');
    return const VoiceCaptureStartResult(VoiceCaptureStartStatus.started);
  }

  // Release locally even if the control packet stalls. A failed mute must
  // close the session before another capture can claim the microphone.
  Future<void> _releaseMicrophone() async {
    final local = _microphoneLocal;
    if (local == null) return;
    _microphoneLocal = null;
    _captureCleanupCount++;
    try {
      await local.setMicrophoneEnabled(false).timeout(connectTimeout);
    } catch (error) {
      NimmyLogger.warn(
        'Microphone mute failed. Closing the voice session.',
        category: LogCategory.voice,
        error: error,
      );
      if (identical(local, _room?.localParticipant)) await endSession();
    } finally {
      _captureCleanupCount--;
    }
  }

  @override
  Future<void> stopListening() async {
    if (_captureStarting) return cancelListening();
    if (!_isListening) return;
    final requestId = _captureRequestId;
    _captureCleanupCount++;
    try {
      _isListening = false;
      final release = _releaseMicrophone();
      _onStatus?.call('notListening');
      await Future.wait<void>([
        release,
        if (requestId != null && requestId == _captureRequestId)
          _publish(<String, Object?>{
            'type': VoiceClientMessage.captureStop,
            'request_id': requestId,
          }).timeout(connectTimeout, onTimeout: () => false).then<void>((_) {}),
      ]);
      if (requestId != _captureRequestId) return;
      final partial = _partialTranscript.trim();
      if (partial.isNotEmpty && !_finalDelivered) {
        unawaited(_deliverFinalAfterGrace(requestId, partial));
      }
    } finally {
      _captureCleanupCount--;
    }
  }

  @override
  Future<void> cancelListening() async {
    final wasStarting = _captureStarting;
    ++_captureGeneration;
    _captureStarting = false;
    _captureCleanupCount++;
    final requestId = _captureRequestId;
    _captureRequestId = null;
    _isListening = false;
    _finalDelivered = true;
    _partialTranscript = '';
    _onTranscript = null;
    _onError = null;
    _onStatus = null;
    try {
      if (wasStarting) {
        await endSession();
      } else {
        await Future.wait<void>([
          _releaseMicrophone(),
          if (requestId != null)
            _publish(<String, Object?>{
                  'type': VoiceClientMessage.captureCancel,
                  'request_id': requestId,
                })
                .timeout(connectTimeout, onTimeout: () => false)
                .then<void>((_) {}),
        ]);
      }
    } finally {
      _captureCleanupCount--;
    }
  }

  @override
  Future<bool> speak(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _disposed) return false;
    final speech = ++_speechGeneration;
    final generation = _generation;
    _speechStarting = true;
    bool current() =>
        !_disposed && speech == _speechGeneration && generation == _generation;
    try {
      await _ensureConnected();
    } on VoiceTokenException catch (error) {
      NimmyLogger.warn(
        'LiveKit speech connection failed',
        category: LogCategory.voice,
        error: error,
      );
      return false;
    } catch (error) {
      NimmyLogger.warn(
        'LiveKit speech connection failed',
        category: LogCategory.voice,
        error: error,
      );
      return false;
    } finally {
      if (speech == _speechGeneration) _speechStarting = false;
    }
    if (!current()) return false;
    final clipped = trimmed.length > VoiceProtocol.maxSpeakChars
        ? trimmed.substring(0, VoiceProtocol.maxSpeakChars)
        : trimmed;
    final requestId = const Uuid().v4();
    final completer = Completer<bool>();

    final previous = _speechDone;
    if (previous != null && !previous.isCompleted) previous.complete(false);

    _speechRequestId = requestId;
    _speechDone = completer;
    final sent = await _publish(<String, Object?>{
      'type': VoiceClientMessage.speak,
      'request_id': requestId,
      'text': clipped,
    });
    if (!sent || !current()) {
      if (identical(_speechDone, completer)) {
        _speechDone = null;
        _speechRequestId = null;
      }
      if (!completer.isCompleted) completer.complete(false);
      return false;
    }
    _onStatus?.call('speaking');

    try {
      return await completer.future.timeout(speechTimeout);
    } on TimeoutException {
      if (identical(_speechDone, completer)) {
        _speechDone = null;
        _speechRequestId = null;
      }
      await _publish(<String, Object?>{
        'type': VoiceClientMessage.speakStop,
        'request_id': requestId,
      });
      return false;
    }
  }

  @override
  Future<bool> stopSpeaking() async {
    final wasStarting = _speechStarting;
    ++_speechGeneration;
    _speechStarting = false;
    final requestId = _speechRequestId;
    final completer = _speechDone;
    _speechDone = null;
    _speechRequestId = null;
    if (completer != null && !completer.isCompleted) completer.complete(false);
    if (wasStarting) {
      await endSession();
      return true;
    }
    if (requestId != null) {
      return _publish(<String, Object?>{
        'type': VoiceClientMessage.speakStop,
        'request_id': requestId,
      });
    }
    return true;
  }

  @override
  Future<void> shutdown() async {
    if (_disposed) return;
    _disposed = true;
    await endSession();
    _tokenSource.close();
  }

  Future<void> endSession() async {
    ++_generation;
    ++_captureGeneration;
    ++_speechGeneration;
    _captureStarting = false;
    _speechStarting = false;
    final enabling = _microphoneEnabling;
    final local = _microphoneLocal ?? _room?.localParticipant;
    _microphoneLocal = null;
    _ready = null;
    _connecting = null;
    _onTranscript = null;
    _onError = null;
    _onStatus = null;
    _isListening = false;
    _captureRequestId = null;
    final completer = _speechDone;
    _speechDone = null;
    _speechRequestId = null;
    if (completer != null && !completer.isCompleted) completer.complete(false);
    await _disconnectRoom();
    if (enabling != null) {
      try {
        await enabling;
      } catch (_) {
        /* Mute after failed enable. */
      }
    }
    if (enabling != null) await local?.setMicrophoneEnabled(false);
  }

  // -- connection ---------------------------------------------------------

  Future<void> _ensureConnected() {
    if (_disposed) {
      return Future<void>.error(
        const VoiceTokenException(
          'The voice channel has been closed.',
          code: 'closed',
        ),
      );
    }
    if (_connected) return Future<void>.value();
    final inFlight = _connecting;
    if (inFlight != null) return inFlight;

    final future = _connect();
    _connecting = future;
    return future.whenComplete(() {
      if (identical(_connecting, future)) _connecting = null;
    });
  }

  Future<void> _connect() async {
    final generation = _generation;
    await _disconnectRoom();
    final credentials = await _tokenSource.fetch();
    if (generation != _generation) throw StateError('Voice session closed');
    if (credentials.isExpired) {
      throw const VoiceTokenException(
        'The voice session token expired before connecting.',
        code: 'token_expired',
      );
    }

    final room = _roomFactory();
    final ready = Completer<void>();
    _ready = ready;
    final listener = room.createListener()
      ..on<lk.DataReceivedEvent>((event) {
        if (generation != _generation || event.topic != VoiceProtocol.topic) {
          return;
        }
        _handleServerPacket(event.data);
      })
      ..on<lk.RoomDisconnectedEvent>((event) {
        if (identical(_room, room)) _handleDisconnected();
      });

    _room = room;
    _roomListener = listener;

    try {
      await room
          .connect(credentials.url, credentials.token)
          .timeout(connectTimeout);
      final local = room.localParticipant;
      if (local == null) {
        throw StateError('LiveKit room has no local participant.');
      }
      final deadline = Stopwatch()..start();
      while (!ready.isCompleted &&
          generation == _generation &&
          deadline.elapsed < connectTimeout) {
        await _publish(<String, Object?>{'type': VoiceClientMessage.ping});
        await Future.any<void>([
          ready.future,
          Future<void>.delayed(const Duration(milliseconds: 350)),
        ]);
      }
      if (generation != _generation) throw StateError('Voice session closed');
      if (!ready.isCompleted) throw TimeoutException('Voice agent unavailable');
      _connected = true;
      NimmyLogger.info(
        'LiveKit voice channel connected',
        category: LogCategory.voice,
        context: {'room': credentials.room},
      );
    } on TimeoutException {
      if (identical(room, _room)) await _disconnectRoom();
      throw const VoiceTokenException(
        'Timed out connecting to the voice channel.',
        code: 'connect_timeout',
      );
    } catch (error) {
      if (identical(room, _room)) await _disconnectRoom();
      NimmyLogger.warn(
        'LiveKit room connection failed',
        category: LogCategory.voice,
        error: error,
      );
      throw const VoiceTokenException(
        'Could not connect to the voice channel.',
        code: 'connect_failed',
      );
    }
  }

  Future<void> _disconnectRoom() async {
    _connected = false;
    final listener = _roomListener;
    _roomListener = null;
    final room = _room;
    _room = null;
    listener?.dispose();
    if (room == null) return;
    try {
      await room.disconnect();
    } catch (error) {
      NimmyLogger.warn(
        'LiveKit room disconnect failed',
        category: LogCategory.voice,
        error: error,
      );
    }
    try {
      await room.dispose();
    } catch (error) {
      NimmyLogger.warn(
        'LiveKit room dispose failed',
        category: LogCategory.voice,
        error: error,
      );
    }
  }

  void _handleDisconnected() {
    _connected = false;
    final wasListening = _isListening;
    _isListening = false;
    _onStatus?.call('disconnected');
    final speech = _speechDone;
    _speechDone = null;
    _speechRequestId = null;
    if (speech != null && !speech.isCompleted) speech.complete(false);
    if (wasListening) {
      _onError?.call(
        const VoiceCaptureError(
          code: VoiceFailureCode.networkError,
          message:
              'The voice connection dropped. Tap the microphone to reconnect, or type instead.',
          permanent: false,
        ),
      );
    }
  }

  // -- packets ------------------------------------------------------------

  Future<bool> _publish(Map<String, Object?> message) async {
    final room = _room;
    final local = room?.localParticipant;
    if (local == null) return false;
    final payload = Uint8List.fromList(
      utf8.encode(VoiceProtocol.encode(message)),
    );
    try {
      await local.publishData(
        payload,
        reliable: true,
        topic: VoiceProtocol.topic,
      );
      return true;
    } catch (error) {
      NimmyLogger.warn(
        'LiveKit voice packet publish failed',
        category: LogCategory.voice,
        error: error,
      );
      return false;
    }
  }

  void _handleServerPacket(List<int> bytes) {
    final message = VoiceProtocol.decode(bytes);
    if (message == null) return;
    final type = VoiceProtocol.stringField(message, 'type');
    switch (type) {
      case VoiceServerMessage.transcript:
        _handleTranscript(message);
        break;
      case VoiceServerMessage.speechDone:
        _handleSpeechDone(message);
        break;
      case VoiceServerMessage.speechStarted:
        _onStatus?.call('speaking');
        break;
      case VoiceServerMessage.state:
        final value = VoiceProtocol.stringField(message, 'value');
        final ready = _ready;
        if (value == 'idle' && ready != null && !ready.isCompleted) {
          ready.complete();
        }
        if (_connected && value != null) _onStatus?.call(value);
        break;
      case VoiceServerMessage.error:
        final text =
            VoiceProtocol.stringField(message, 'message') ??
            'The voice service reported an error.';
        _onError?.call(
          VoiceCaptureError(
            code: VoiceFailureCode.unknown,
            message: text,
            permanent: false,
          ),
        );
        break;
    }
  }

  void _handleTranscript(Map<String, Object?> message) {
    final requestId = VoiceProtocol.stringField(message, 'request_id');
    if (_finalDelivered || requestId == null || requestId != _captureRequestId) {
      return;
    }
    final text = VoiceProtocol.stringField(message, 'text') ?? '';
    if (text.isNotEmpty) _partialTranscript = text;
    final isFinal = VoiceProtocol.boolField(message, 'final') ?? false;
    if (isFinal) {
      _finalDelivered = true;
      _isListening = false;
      unawaited(_releaseMicrophone());
    }
    _onTranscript?.call(text.isEmpty ? _partialTranscript : text, isFinal);
  }

  void _handleSpeechDone(Map<String, Object?> message) {
    final requestId = VoiceProtocol.stringField(message, 'request_id');
    if (requestId == null || requestId != _speechRequestId) return;
    final status = VoiceProtocol.stringField(message, 'status') ?? 'error';
    final completer = _speechDone;
    _speechDone = null;
    _speechRequestId = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(status == 'completed');
    }
    _onStatus?.call('idle');
  }

  Future<void> _deliverFinalAfterGrace(String? requestId, String text) async {
    await Future<void>.delayed(finalTranscriptGrace);
    if (_finalDelivered || _captureRequestId != requestId) return;
    _finalDelivered = true;
    _isListening = false;
    _onTranscript?.call(text, true);
  }
}
