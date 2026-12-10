import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class OwnerUnlockPlatform {
  Future<bool> authenticate();
  Future<void> lock();
  Future<void> openSecuritySettings();
}

class AndroidOwnerUnlockPlatform implements OwnerUnlockPlatform {
  static const _channel = MethodChannel('ai.nimmy.nimmy/owner_access');
  @override
  Future<bool> authenticate() async =>
      await _channel.invokeMethod<bool>('authenticate') == true;
  @override
  Future<void> lock() => _channel.invokeMethod<void>('lock');
  @override
  Future<void> openSecuritySettings() =>
      _channel.invokeMethod<void>('openSecuritySettings');
}

class OwnerLockService extends ChangeNotifier {
  OwnerLockService({OwnerUnlockPlatform? platform})
    : _platform = platform ?? AndroidOwnerUnlockPlatform();
  final OwnerUnlockPlatform _platform;
  bool _unlocked = false, _authenticating = false, _disposed = false;
  int _generation = 0;
  String? _error;
  bool get unlocked => _unlocked;
  bool get authenticating => _authenticating;
  String? get error => _error;
  Future<bool> unlock() async {
    if (_disposed || _authenticating) return false;
    final generation = ++_generation;
    _authenticating = true;
    _error = null;
    notifyListeners();
    try {
      final accepted = await _platform.authenticate();
      if (_disposed || generation != _generation) return false;
      _unlocked = accepted;
      if (!accepted) {
        _error = 'Owner verification was not completed. Try again.';
      }
      return accepted;
    } catch (_) {
      if (!_disposed && generation == _generation) {
        _error = 'Set a device PIN, pattern or password, then unlock Nimmy.';
      }
      return false;
    } finally {
      if (!_disposed && generation == _generation) {
        _authenticating = false;
        notifyListeners();
      }
    }
  }

  Future<void> lock() async {
    ++_generation;
    _unlocked = false;
    _authenticating = false;
    if (!_disposed) notifyListeners();
    try {
      await _platform.lock();
    } catch (_) {
      /* UI stays locked. */
    }
  }

  Future<void> openSecuritySettings() => _platform.openSecuritySettings();
  @override
  void dispose() {
    ++_generation;
    _disposed = true;
    super.dispose();
  }
}
