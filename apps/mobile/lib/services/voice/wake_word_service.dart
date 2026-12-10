import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logging/nimmy_logger.dart';
import '../../models/wake_word.dart';
import 'wake_word_platform.dart';

class WakeWordService extends ChangeNotifier {
  WakeWordService({required WakeWordPlatform platform}) : _platform = platform;
  final WakeWordPlatform _platform;
  final _detections = StreamController<WakeWordEvent>.broadcast();
  StreamSubscription<WakeWordEvent>? _subscription;
  WakeWordCapabilities _capabilities = const WakeWordCapabilities.unavailable();
  WakeWordStatus _status = WakeWordStatus.unsupported;
  String? _errorCode;
  String? _message;
  String? _recovery;
  bool _optedIn = false;
  bool _disposed = false;
  Object? _audioOwner;
  Object? _audioLease;
  Future<bool>? _audioAcquire;
  bool _wakeMayOwnAudio = false;

  bool get optedIn => _optedIn;
  bool audioOwnedBy(Object owner) => identical(_audioOwner, owner);

  /// Restore the choice without starting a background microphone.
  void restoreOptIn(bool enabled) {
    _optedIn = enabled;
    notifyListeners();
  }

  Future<WakeWordOperationResult> setOptIn(bool enabled) async {
    _optedIn = enabled;
    if (!enabled) return disable();
    final result = await enable();
    if (!result.success) _optedIn = false;
    notifyListeners();
    return result;
  }

  Future<bool> acquireAudio(Object owner) {
    if (_disposed || (_audioOwner != null && !audioOwnedBy(owner))) {
      return Future.value(false);
    }
    if (audioOwnedBy(owner)) return _audioAcquire ?? Future.value(true);
    _audioOwner = owner;
    final lease = Object();
    _audioLease = lease;
    final acquisition = _acquireReservedAudio(owner, lease);
    _audioAcquire = acquisition;
    return acquisition;
  }

  Future<bool> _acquireReservedAudio(Object owner, Object lease) async {
    if (isEnabled) {
      final result = await pause(reason: 'audio_owner');
      if (!result.success || !result.audioReleased) {
        if (identical(_audioLease, lease)) {
          _audioOwner = null;
          _audioLease = null;
          _audioAcquire = null;
        }
        return false;
      }
    }
    return !_disposed && identical(_audioLease, lease) && audioOwnedBy(owner);
  }

  Future<void> releaseAudio(Object owner, {bool resumeWake = true}) async {
    if (!audioOwnedBy(owner)) return;
    final lease = _audioLease;
    final acquisition = _audioAcquire;
    if (acquisition != null) await acquisition;
    if (!identical(_audioLease, lease) || !audioOwnedBy(owner)) return;
    _audioOwner = null;
    _audioLease = null;
    _audioAcquire = null;
    if (!_disposed && resumeWake && _optedIn && isEnabled) await resume();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  WakeWordCapabilities get capabilities => _capabilities;
  WakeWordStatus get status => _status;
  String? get errorCode => _errorCode;
  String? get message => _message;
  String? get recovery => _recovery;
  Stream<WakeWordEvent> get detections => _detections.stream;
  bool get isEnabled =>
      _wakeMayOwnAudio ||
      _capabilities.serviceRunning ||
      switch (_status) {
        WakeWordStatus.starting ||
        WakeWordStatus.active ||
        WakeWordStatus.paused ||
        WakeWordStatus.wakeDetected => true,
        _ => false,
      };
  bool get canEnable =>
      _capabilities.supported &&
      _capabilities.local &&
      _capabilities.modelInstalled &&
      _capabilities.featureModelsInstalled;

  Future<void> initialize() async {
    _subscription ??= _platform.events.listen(
      _handleEvent,
      onError: (Object error, StackTrace stackTrace) {
        _status = WakeWordStatus.error;
        _errorCode = 'WAKE_EVENT_STREAM_FAILED';
        _message = 'Wake detection status is unavailable.';
        _recovery = 'Restart Nimmy or use the microphone button.';
        NimmyLogger.error(
          'Wake-word event stream failed',
          category: LogCategory.voice,
          error: error,
          stackTrace: stackTrace,
        );
        notifyListeners();
      },
    );
    await refreshCapabilities();
  }

  Future<void> refreshCapabilities() async {
    _capabilities = await _platform.capabilities();
    _status = _capabilities.status;
    notifyListeners();
  }

  Future<WakeWordOperationResult> enable({double threshold = 0.50}) async {
    if (!_optedIn || _disposed) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'WAKE_OPT_IN_REQUIRED',
        message: 'Enable wake detection explicitly in Settings.',
      );
    }
    if (_audioOwner != null) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'AUDIO_BUSY',
        message:
            'Finish the current audio session before enabling wake detection.',
      );
    }
    _clearError();
    _status = WakeWordStatus.starting;
    _wakeMayOwnAudio = true;
    notifyListeners();
    final result = await _platform.start(threshold: threshold);
    if (_disposed || !_optedIn) {
      await _platform.stop();
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'CANCELLED',
      );
    }
    _applyOperation(result);
    if (result.success) _status = result.status ?? WakeWordStatus.starting;
    _capabilities = await _platform.capabilities();
    notifyListeners();
    return result;
  }

  Future<WakeWordOperationResult> disable() async {
    _optedIn = false;
    final result = await _platform.stop();
    _applyOperation(result);
    if (result.success) {
      _status = WakeWordStatus.stopped;
      if (result.audioReleased) _wakeMayOwnAudio = false;
    }
    _capabilities = await _platform.capabilities();
    notifyListeners();
    return result;
  }

  Future<WakeWordOperationResult> pause({required String reason}) async {
    if (_disposed) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'DISPOSED',
      );
    }
    if (!isEnabled) {
      return const WakeWordOperationResult(
        success: true,
        status: WakeWordStatus.stopped,
        audioReleased: true,
      );
    }
    try {
      final result = await _platform
          .pause(reason: reason)
          .timeout(const Duration(seconds: 3));
      if (!result.success || !result.audioReleased) {
        final failure = WakeWordOperationResult(
          success: false,
          errorCode: result.errorCode ?? 'AUDIO_RELEASE_UNCONFIRMED',
          message:
              result.message ??
              'Wake microphone release was not acknowledged. Try again.',
          recovery:
              'Stop wake detection before starting another audio session.',
        );
        _applyOperation(failure);
        return failure;
      }
      _wakeMayOwnAudio = false;
      _status = result.status ?? WakeWordStatus.paused;
      notifyListeners();
      return result;
    } on TimeoutException {
      const failure = WakeWordOperationResult(
        success: false,
        errorCode: 'AUDIO_RELEASE_TIMEOUT',
        message: 'Wake microphone release timed out.',
      );
      _applyOperation(failure);
      return failure;
    } catch (_) {
      const failure = WakeWordOperationResult(
        success: false,
        errorCode: 'AUDIO_RELEASE_UNCONFIRMED',
        message: 'Wake microphone release could not be confirmed.',
      );
      _applyOperation(failure);
      return failure;
    }
  }

  Future<WakeWordOperationResult> resume() async {
    if (_disposed || !_optedIn || _audioOwner != null || !isEnabled) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'WAKE_RESUME_BLOCKED',
        message: 'Wake detection is disabled or audio is in use.',
      );
    }
    _wakeMayOwnAudio = true;
    final result = await _platform.resume();
    _applyOperation(result);
    if (result.success) _status = result.status ?? WakeWordStatus.starting;
    notifyListeners();
    return result;
  }

  void _handleEvent(WakeWordEvent event) {
    if (_disposed) return;
    _status = event.status;
    if (event.status == WakeWordStatus.active ||
        event.status == WakeWordStatus.starting ||
        event.isDetection) {
      _wakeMayOwnAudio = true;
    } else if (event.status == WakeWordStatus.stopped) {
      _wakeMayOwnAudio = false;
    }
    if (event.isError) {
      _errorCode = event.errorCode;
      _message = event.message;
      _recovery = event.recovery;
      NimmyLogger.warn(
        'Wake-word service error',
        category: LogCategory.voice,
        context: {'errorCode': event.errorCode},
      );
    } else if (event.isDetection && _optedIn && _audioOwner == null) {
      _clearError();
      _detections.add(event);
      NimmyLogger.info(
        'Local wake phrase detected',
        category: LogCategory.voice,
        context: {'score': event.score, 'local': event.local},
      );
    }
    notifyListeners();
  }

  void _applyOperation(WakeWordOperationResult result) {
    if (result.success) {
      _clearError();
      return;
    }
    _status = WakeWordStatus.error;
    _errorCode = result.errorCode;
    _message = result.message;
    _recovery = result.recovery;
    notifyListeners();
  }

  void _clearError() {
    _errorCode = null;
    _message = null;
    _recovery = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _audioOwner = null;
    _audioLease = null;
    _audioAcquire = null;
    _subscription?.cancel();
    _detections.close();
    super.dispose();
  }
}
