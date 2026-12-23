import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class OwnerUnlockPlatform {
  Future<bool> authenticate();
  Future<void> lock();
  Future<void> openSecuritySettings();
}

@immutable
class OwnerAccessSnapshot {
  const OwnerAccessSnapshot({
    required this.appLockEnabled,
    required this.unlocked,
    required this.foreground,
    required this.phoneUnlocked,
    this.stateVersion = 0,
  });
  final bool appLockEnabled;
  final bool unlocked;
  final bool foreground;
  final bool phoneUnlocked;
  final int stateVersion;
}

/// Session-aware platforms can offer direct Home without removing native gates.
abstract interface class OwnerSessionPlatform implements OwnerUnlockPlatform {
  Future<OwnerAccessSnapshot> openSession();
  Future<OwnerAccessSnapshot> readState();
  Future<OwnerAccessSnapshot> setAppLockEnabled(bool enabled);
  Future<void> closeSession();
}

class AndroidOwnerUnlockPlatform implements OwnerSessionPlatform {
  static const _channel = MethodChannel('ai.nimmy.nimmy/owner_access');
  int? _sessionId;

  Map<String, Object> _arguments([Map<String, Object> extra = const {}]) {
    final session = _sessionId;
    if (session == null) {
      throw PlatformException(code: 'OWNER_SESSION_CLOSED');
    }
    return {'sessionId': session, ...extra};
  }

  OwnerAccessSnapshot _decode(Object? value, {required int expected}) {
    if (value is! Map ||
        value['sessionId'] != expected ||
        value['stateVersion'] is! int ||
        value['stateVersion'] < 0 ||
        value['appLockEnabled'] is! bool ||
        value['unlocked'] is! bool ||
        value['foreground'] is! bool ||
        value['phoneUnlocked'] is! bool ||
        (value['unlocked'] == true &&
            (value['foreground'] != true || value['phoneUnlocked'] != true))) {
      throw PlatformException(code: 'INVALID_OWNER_STATE');
    }
    return OwnerAccessSnapshot(
      appLockEnabled: value['appLockEnabled'] as bool,
      unlocked: value['unlocked'] as bool,
      foreground: value['foreground'] as bool,
      phoneUnlocked: value['phoneUnlocked'] as bool,
      stateVersion: value['stateVersion'] as int,
    );
  }

  @override
  Future<OwnerAccessSnapshot> openSession() async {
    final value = await _channel.invokeMethod<Object?>('openSession');
    if (value is! Map ||
        value['sessionId'] is! int ||
        value['sessionId'] <= 0) {
      throw PlatformException(code: 'INVALID_OWNER_STATE');
    }
    final session = value['sessionId'] as int;
    final state = _decode(value, expected: session);
    _sessionId = session;
    return state;
  }

  Future<OwnerAccessSnapshot> _read(
    String method, [
    Map<String, Object> extra = const {},
  ]) async {
    final arguments = _arguments(extra);
    final session = arguments['sessionId'] as int;
    final value = await _channel.invokeMethod<Object?>(method, arguments);
    if (_sessionId != session) {
      throw PlatformException(code: 'OWNER_SESSION_CHANGED');
    }
    return _decode(value, expected: session);
  }

  @override
  Future<OwnerAccessSnapshot> readState() => _read('readState');

  @override
  Future<OwnerAccessSnapshot> setAppLockEnabled(bool enabled) =>
      _read('setAppLockEnabled', {'enabled': enabled});

  @override
  Future<bool> authenticate() async =>
      await _channel.invokeMethod<bool>('authenticate', _arguments()) == true;

  @override
  Future<void> lock() => _channel.invokeMethod<void>('lock', _arguments());

  @override
  Future<void> closeSession() async {
    final session = _sessionId;
    if (session != null) {
      await _channel.invokeMethod<void>('closeSession', {'sessionId': session});
      if (_sessionId == session) _sessionId = null;
    }
  }

  @override
  Future<void> openSecuritySettings() =>
      _channel.invokeMethod<void>('openSecuritySettings');
}

class OwnerLockService extends ChangeNotifier {
  OwnerLockService({OwnerUnlockPlatform? platform})
    : _platform = platform ?? AndroidOwnerUnlockPlatform();
  final OwnerUnlockPlatform _platform;
  Future<void>? _initialization;
  Future<void>? _closing;
  bool _nativeClosed = false;
  bool _unlocked = false, _authenticating = false, _disposed = false;
  bool _appLockEnabled = true, _initialized = false, _closed = false;
  bool _foreground = true, _awaitingForegroundRead = false;
  OwnerAccessSnapshot? _latestState;
  int _generation = 0, _observation = 0;
  String? _error;
  bool get unlocked => _unlocked;
  bool get phoneReady =>
      _latestState?.phoneUnlocked == true && _latestState?.foreground == true;
  bool get checkingDirectAccess =>
      !_appLockEnabled &&
      _latestState?.unlocked == true &&
      _awaitingForegroundRead;

  Future<void> retryAdmission() async {
    await refresh();
    // The personal APK follows Android's keyguard only. A delayed/denied
    // native admission must never be turned into an extra credential request.
    if (phoneOnly) return;
    if (_disposed ||
        _closed ||
        !_foreground ||
        _awaitingForegroundRead ||
        _unlocked ||
        _appLockEnabled ||
        !phoneReady ||
        _error != null) {
      return;
    }
    // Direct mode on an unlocked phone can still be manually locked.
    // Only an explicit Retry may ask Android to verify this session.
    await unlock();
  }

  bool get authenticating => _authenticating;
  bool get phoneOnly => kDebugMode && _platform is AndroidOwnerUnlockPlatform;
  bool get appLockEnabled => _appLockEnabled;
  bool get supportsAppLockPreference =>
      _initialized && !_closed && _platform is OwnerSessionPlatform;
  String? get error => _error;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    final platform = _platform;
    if (platform is! OwnerSessionPlatform) return;
    final generation = _generation;
    final state = await platform.openSession();
    if (_disposed || _closed || generation != _generation) {
      await platform.closeSession();
      return;
    }
    _initialized = true;
    _apply(state);
    notifyListeners();
  }

  void _apply(OwnerAccessSnapshot state, {bool admissionRead = false}) {
    // A late reply cannot confirm foreground access. In particular, never
    // reapply a cached unlock after suspend or a manual lock.
    if (_latestState != null &&
        state.stateVersion < _latestState!.stateVersion) {
      return;
    }
    _latestState = state;
    if (admissionRead) _awaitingForegroundRead = false;
    final latest = _latestState!;
    _appLockEnabled = latest.appLockEnabled;
    _unlocked =
        _foreground &&
        !_awaitingForegroundRead &&
        latest.unlocked &&
        latest.foreground &&
        latest.phoneUnlocked;
  }

  Future<void> resume() async {
    if (_disposed || _closed || _platform is! OwnerSessionPlatform) return;
    _foreground = true;
    _awaitingForegroundRead = true;
    _unlocked = false;
    notifyListeners();
    await refresh();
  }

  /// Resume can re-admit only the same native-bound session. It never prompts
  /// for credentials or starts wake/microphone capture.
  Future<void> refresh() async {
    final platform = _platform;
    if (_disposed ||
        _closed ||
        !_initialized ||
        platform is! OwnerSessionPlatform) {
      return;
    }
    final generation = _generation;
    final observation = ++_observation;
    try {
      final state = await platform.readState();
      if (_disposed ||
          _closed ||
          generation != _generation ||
          observation != _observation) {
        return;
      }
      if (_error ==
          'Workspace access could not be confirmed. Unlock your phone and retry.') {
        _error = null;
      }
      _apply(state, admissionRead: true);
    } catch (_) {
      if (_disposed ||
          _closed ||
          generation != _generation ||
          observation != _observation) {
        return;
      }
      _unlocked = false;
      _error = 'Workspace access could not be confirmed. Unlock your phone and retry.';
    }
    notifyListeners();
  }

  Future<void> suspend() async {
    if (_disposed || _closed) return;
    if (_platform is! OwnerSessionPlatform) {
      if (!_authenticating) await lock();
      return;
    }
    _foreground = false;
    _awaitingForegroundRead = true;
    // Native Activity.onPause revokes access and stops private audio. Hide the
    // routed subtree immediately; an OS verification may finish on return.
    if (!_authenticating) ++_generation;
    ++_observation;
    _unlocked = false;
    notifyListeners();
  }

  Future<bool> unlock() async {
    if (_disposed || _closed || _authenticating) return false;
    if (phoneOnly) {
      await refresh();
      return _unlocked;
    }
    final generation = ++_generation;
    ++_observation;
    _authenticating = true;
    _error = null;
    notifyListeners();
    try {
      final accepted = await _platform.authenticate();
      if (_disposed || _closed || generation != _generation) return false;
      final platform = _platform;
      if (accepted && _initialized && platform is OwnerSessionPlatform) {
        final state = await platform.readState();
        if (_disposed || _closed || generation != _generation) return false;
        _apply(state, admissionRead: true);
      } else {
        _unlocked = accepted;
      }
      if (!accepted) {
        _error = 'Phone verification was not completed. Try again.';
      }
      return accepted;
    } catch (_) {
      if (!_disposed && !_closed && generation == _generation) {
        _unlocked = false;
        _error = 'Use your phone PIN or biometric to unlock Nimmy. Check phone security settings if needed.';
      }
      return false;
    } finally {
      if (!_disposed && !_closed && generation == _generation) {
        _authenticating = false;
        notifyListeners();
      }
    }
  }

  Future<bool> setAppLockEnabled(bool enabled) async {
    // No separate app-lock setting or credential prompt in the personal APK.
    // Native policy independently enforces this; do not mutate stored release
    // preferences or claim success without a current native snapshot.
    if (phoneOnly) {
      if (enabled) return false;
      await refresh();
      return _initialized && !_closed && !_appLockEnabled && _error == null;
    }
    final platform = _platform;
    if (!supportsAppLockPreference ||
        _authenticating ||
        platform is! OwnerSessionPlatform) {
      return false;
    }
    final generation = ++_generation;
    ++_observation;
    _authenticating = true;
    _error = null;
    notifyListeners();
    try {
      final state = await platform.setAppLockEnabled(enabled);
      if (_disposed || _closed || generation != _generation) return false;
      if (state.appLockEnabled != enabled) {
        throw StateError('Lock choice was not acknowledged');
      }
      _apply(state);
      return true;
    } catch (_) {
      if (!_disposed && !_closed && generation == _generation) {
        try {
          final state = await platform.readState();
          if (_disposed || _closed || generation != _generation) return false;
          _apply(state);
        } catch (_) {
          if (_disposed || _closed || generation != _generation) return false;
          _unlocked = false;
        }
        _error = 'App lock was not changed. Verify with your phone PIN or biometric, then retry. A phone screen lock is required to enable it.';
      }
      return false;
    } finally {
      if (!_disposed && !_closed && generation == _generation) {
        _authenticating = false;
        notifyListeners();
      }
    }
  }

  Future<void> lock() async {
    if (phoneOnly) {
      // A personal build has no separate app lock. Ask Android again
      // instead of leaving Dart locked after a no-op native call.
      await refresh();
      return;
    }
    ++_generation;
    ++_observation;
    _unlocked = false;
    _authenticating = false;
    if (!_disposed) notifyListeners();
    try {
      await _platform.lock();
    } catch (_) {
      // UI stays locked; a later refresh still needs native admission.
    }
  }

  Future<void> closeOwnerSession() async {
    if (_nativeClosed) return;
    final pending = _closing;
    if (pending != null) return pending;
    _closed = true;
    ++_generation;
    ++_observation;
    _unlocked = false;
    _authenticating = false;
    if (!_disposed) notifyListeners();
    final closing = _closeNative();
    _closing = closing;
    try {
      await closing;
      _nativeClosed = true;
    } finally {
      if (identical(_closing, closing)) _closing = null;
    }
  }

  Future<void> _closeNative() async {
    final platform = _platform;
    if (platform is! OwnerSessionPlatform) return platform.lock();
    try {
      await _initialization;
    } finally {
      await platform.closeSession();
    }
  }

  Future<void> openSecuritySettings() => _platform.openSecuritySettings();

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    ++_generation;
    ++_observation;
    unawaited(closeOwnerSession().catchError((Object _) {}));
    super.dispose();
  }
}
