import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logging/nimmy_logger.dart';
import '../../models/wake_word.dart';
import 'wake_word_platform.dart';

/// One native wake engine and one acknowledged microphone lease per owner.
class WakeWordService extends ChangeNotifier {
  WakeWordService({
    required WakeWordPlatform platform,
    DateTime Function()? now,
  }) : _platform = platform,
       _now = now ?? DateTime.now;
  final WakeWordPlatform _platform;
  final DateTime Function() _now;
  final _detections = StreamController<WakeWordEvent>.broadcast();
  StreamSubscription<WakeWordEvent>? _subscription;
  Future<void>? _initialization;
  Future<void> _engineTail = Future.value();
  WakeWordCapabilities _capabilities = const WakeWordCapabilities.unavailable();
  WakeWordStatus _status = WakeWordStatus.unsupported;
  String? _errorCode, _message, _recovery;
  bool _optedIn = false, _disposed = false;
  bool _activationAllowed = false, _explicitRunRequested = false;
  bool _suspended = true, _wakeMayOwnAudio = false;
  int _scopeVersion = 0;
  int? _generation;
  DateTime? _runStartedAt;
  Object? _audioOwner, _audioLease;
  Future<bool>? _audioAcquire;

  bool get optedIn => _optedIn;
  bool get activationAllowed => _activationAllowed;
  bool get explicitlyStarted => _explicitRunRequested;
  bool get hasAudioOwner => _audioOwner != null;
  bool get suspended => _suspended;
  int? get generation => _generation;
  DateTime? get runStartedAt => _runStartedAt;
  bool audioOwnedBy(Object owner) => identical(_audioOwner, owner);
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
      _capabilities.featureModelsInstalled &&
      _capabilities.modelStatus != 'invalid' &&
      _capabilities.activationScope == 'foreground_owner_unlocked' &&
      _capabilities.recommendedThreshold.isFinite &&
      _capabilities.recommendedThreshold > 0 &&
      _capabilities.recommendedThreshold < 1;

  /// Production opts into restarting the previously consented foreground
  /// listener. No microphone may start until the device/owner scope is admitted.
  /// Other callers keep the explicit-start behavior unless they opt in.
  void restoreOptIn(bool enabled, {bool autoStartOnForeground = false}) {
    if (_disposed) return;
    _optedIn = enabled;
    _explicitRunRequested = enabled && autoStartOnForeground;
    notifyListeners();
  }

  Future<WakeWordOperationResult> setOptIn(bool enabled) async {
    if (!enabled) return disable();
    _optedIn = true;
    final result = await enable();
    if (!result.success) {
      _optedIn = false;
      _explicitRunRequested = false;
    }
    notifyListeners();
    return result;
  }

  /// Called by the app-wide foreground/owner gate. It does not change consent.
  Future<void> updateActivationScope({required bool allowed}) async {
    if (_disposed || _activationAllowed == allowed) return;
    _activationAllowed = allowed;
    ++_scopeVersion;
    if (!allowed) {
      _runStartedAt = null;
      if (isEnabled || _explicitRunRequested) await suspend();
    } else if (_optedIn && _explicitRunRequested && !hasAudioOwner) {
      await resume();
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() => _initialization ??= _initialize();
  Future<void> _initialize() async {
    _subscription = _platform.events.listen(
      _handleEvent,
      onError: (Object error, StackTrace stackTrace) {
        _applyOperation(
          const WakeWordOperationResult(
            success: false,
            errorCode: 'WAKE_EVENT_STREAM_FAILED',
            message: 'Wake detection status is unavailable.',
            recovery: 'Restart Nimmy or use the microphone button.',
          ),
        );
        NimmyLogger.error(
          'Wake-word event stream failed',
          category: LogCategory.voice,
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
    await refreshCapabilities();
  }

  void _observeGeneration(int? value) {
    if (value != null && (_generation == null || value > _generation!)) {
      _generation = value;
    }
  }

  Future<void> refreshCapabilities() async {
    final next = await _platform.capabilities();
    if (_disposed) return;
    _capabilities = next;
    _observeGeneration(next.generation);
    if (!_explicitRunRequested && !isEnabled) _status = next.status;
    notifyListeners();
  }

  Future<WakeWordOperationResult> _engine(
    Future<WakeWordOperationResult> Function() action,
  ) {
    final result = _engineTail.then((_) async {
      if (_disposed) {
        return const WakeWordOperationResult(
          success: false,
          errorCode: 'DISPOSED',
        );
      }
      try {
        return await action();
      } catch (_) {
        const failure = WakeWordOperationResult(
          success: false,
          errorCode: 'WAKE_OPERATION_FAILED',
          message: 'Wake detection could not confirm its microphone state.',
          recovery: 'Use the microphone button after stopping wake detection.',
        );
        _applyOperation(failure);
        return failure;
      }
    });
    _engineTail = result.then<void>((_) {});
    return result;
  }

  /// An explicit user start. The model metadata owns the operating threshold.
  Future<WakeWordOperationResult> enable({double threshold = 0.50}) {
    if (!_optedIn || _disposed) {
      return Future.value(
        const WakeWordOperationResult(
          success: false,
          errorCode: 'WAKE_OPT_IN_REQUIRED',
          message: 'Enable wake detection explicitly in Settings.',
        ),
      );
    }
    if (!_activationAllowed) {
      return Future.value(
        const WakeWordOperationResult(
          success: false,
          errorCode: 'WAKE_OWNER_FOREGROUND_REQUIRED',
          message:
              'Keep Nimmy open and unlock the owner before starting wake detection.',
        ),
      );
    }
    _explicitRunRequested = true;
    return _engine(_start);
  }

  Future<WakeWordOperationResult> _start() async {
    if (!_activationAllowed || !_optedIn || !_explicitRunRequested) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'WAKE_OWNER_FOREGROUND_REQUIRED',
      );
    }
    if (hasAudioOwner) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'AUDIO_BUSY',
        message:
            'Finish the current audio session before enabling wake detection.',
      );
    }
    if (!canEnable) {
      return WakeWordOperationResult(
        success: false,
        errorCode: 'WAKE_MODEL_UNAVAILABLE',
        message:
            _capabilities.validationError ??
            'The Nimmy wake model is unavailable or failed validation. Use the microphone button.',
      );
    }
    if (!_suspended &&
        (_status == WakeWordStatus.active ||
            _status == WakeWordStatus.starting)) {
      return WakeWordOperationResult(
        success: true,
        status: _status,
        generation: _generation,
      );
    }
    final scope = _scopeVersion;
    _clearError();
    _status = WakeWordStatus.starting;
    _wakeMayOwnAudio = true;
    _suspended = false;
    _runStartedAt = _now();
    notifyListeners();
    final result = await _platform.start(
      threshold: _capabilities.recommendedThreshold,
    );
    _observeGeneration(result.generation);
    if (_disposed ||
        !_optedIn ||
        !_activationAllowed ||
        scope != _scopeVersion) {
      final stopped = await _platform.stop();
      _observeGeneration(stopped.generation);
      _wakeMayOwnAudio = !stopped.audioReleased;
      _suspended = true;
      _status = WakeWordStatus.stopped;
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'CANCELLED',
      );
    }
    _applyOperation(result);
    if (result.success) {
      _status = result.status ?? WakeWordStatus.starting;
    } else {
      _suspended = true;
      if (result.audioReleased) _wakeMayOwnAudio = false;
    }
    await refreshCapabilities();
    notifyListeners();
    return result;
  }

  Future<WakeWordOperationResult> disable() {
    _optedIn = false;
    _explicitRunRequested = false;
    return suspend();
  }

  /// Stop native recording while retaining the user's saved opt-in choice.
  Future<WakeWordOperationResult> suspend() {
    ++_scopeVersion;
    _runStartedAt = null;
    _suspended = true;
    return _engine(() async {
      final result = await _platform.stop();
      _observeGeneration(result.generation);
      _applyOperation(result);
      if (result.success) _status = WakeWordStatus.stopped;
      if (result.audioReleased) _wakeMayOwnAudio = false;
      await refreshCapabilities();
      notifyListeners();
      return result;
    });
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
    notifyListeners();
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
    if (!_disposed &&
        resumeWake &&
        _optedIn &&
        _explicitRunRequested &&
        _activationAllowed) {
      await resume();
    }
    notifyListeners();
  }

  Future<WakeWordOperationResult> pause({required String reason}) =>
      _engine(() async {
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
          _observeGeneration(result.generation);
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
        }
      });

  Future<WakeWordOperationResult> resume() => _engine(() async {
    if (!_optedIn ||
        !_explicitRunRequested ||
        !_activationAllowed ||
        hasAudioOwner) {
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'WAKE_RESUME_BLOCKED',
        message: 'Wake detection is disabled, suspended, or audio is in use.',
      );
    }
    if (_suspended || !isEnabled) return _start();
    if (_status == WakeWordStatus.active ||
        _status == WakeWordStatus.starting) {
      return WakeWordOperationResult(
        success: true,
        status: _status,
        generation: _generation,
      );
    }
    final scope = _scopeVersion;
    _wakeMayOwnAudio = true;
    _runStartedAt = _now();
    final result = await _platform.resume();
    _observeGeneration(result.generation);
    if (!_activationAllowed || !_optedIn || scope != _scopeVersion) {
      final stopped = await _platform.stop();
      _observeGeneration(stopped.generation);
      _wakeMayOwnAudio = !stopped.audioReleased;
      _status = WakeWordStatus.stopped;
      _suspended = true;
      return const WakeWordOperationResult(
        success: false,
        errorCode: 'CANCELLED',
      );
    }
    _applyOperation(result);
    if (result.success) _status = result.status ?? WakeWordStatus.starting;
    notifyListeners();
    return result;
  });

  Future<void> recoverIgnoredDetection() async {
    if (_disposed || hasAudioOwner) return;
    if (_activationAllowed && _optedIn && _explicitRunRequested) {
      await resume();
    } else if (isEnabled) {
      await suspend();
    }
  }

  void _handleEvent(WakeWordEvent event) {
    if (_disposed ||
        (event.generation != null &&
            _generation != null &&
            event.generation! < _generation!)) {
      return;
    }
    _observeGeneration(event.generation);
    if (event.reason == 'notification_stopped') {
      _explicitRunRequested = false;
      _runStartedAt = null;
      _suspended = true;
      ++_scopeVersion;
    }
    _status = event.status;
    if (event.audioReleased) {
      _wakeMayOwnAudio = false;
    } else if (event.status == WakeWordStatus.active ||
        event.status == WakeWordStatus.starting ||
        event.isDetection) {
      _wakeMayOwnAudio = true;
    }
    if (event.isError) {
      _errorCode = event.errorCode;
      _message = event.message;
      _recovery = event.recovery;
      unawaited(refreshCapabilities());
      NimmyLogger.warn(
        'Wake-word service error',
        category: LogCategory.voice,
        context: {'errorCode': event.errorCode},
      );
    } else if (event.isDetection &&
        _optedIn &&
        _explicitRunRequested &&
        _activationAllowed &&
        !hasAudioOwner) {
      _clearError();
      _detections.add(event);
    } else if (event.status == WakeWordStatus.active) {
      unawaited(refreshCapabilities());
    }
    notifyListeners();
  }

  void _applyOperation(WakeWordOperationResult result) {
    _observeGeneration(result.generation);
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
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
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
