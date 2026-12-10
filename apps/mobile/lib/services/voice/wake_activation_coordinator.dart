import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../models/wake_word.dart';
import 'wake_word_service.dart';

class WakeActivationContext {
  const WakeActivationContext({
    required this.foreground,
    required this.ownerUnlocked,
    required this.sessionActive,
    required this.sessionGeneration,
    required this.idle,
    this.deviceVoiceAvailable = true,
  });
  const WakeActivationContext.blocked()
    : foreground = false,
      ownerUnlocked = false,
      sessionActive = false,
      sessionGeneration = -1,
      idle = false,
      deviceVoiceAvailable = false;
  final bool foreground, ownerUnlocked, sessionActive, idle;
  final bool deviceVoiceAvailable;
  final int sessionGeneration;
  bool get allowsScope =>
      foreground && ownerUnlocked && sessionActive && deviceVoiceAvailable;
}

class WakeActivationToken {
  const WakeActivationToken({
    required this.event,
    required this.sessionGeneration,
    required this.scopeVersion,
  });
  final WakeWordEvent event;
  final int sessionGeneration, scopeVersion;
}

/// The only detection subscriber. A wake phrase is never owner authentication.
class WakeActivationCoordinator extends ChangeNotifier {
  WakeActivationCoordinator({
    required WakeWordService wake,
    required VoidCallback openVoice,
    DateTime Function()? now,
  }) : _wake = wake,
       _openVoice = openVoice,
       _now = now ?? DateTime.now {
    _subscription = _wake.detections.listen(_onDetection);
    _wake.addListener(_wakeChanged);
  }
  static const maximumEventAge = Duration(seconds: 4);
  final WakeWordService _wake;
  final VoidCallback _openVoice;
  final DateTime Function() _now;
  late final StreamSubscription<WakeWordEvent> _subscription;
  final _seen = <String>{};
  final _seenOrder = Queue<String>();
  WakeActivationContext _context = const WakeActivationContext.blocked();
  WakeActivationToken? _pending, _inFlight;
  Timer? _expiry;
  int _scopeVersion = 0;
  bool _disposed = false;
  bool _hadAudioOwner = false;
  WakeActivationToken? get pending => _pending;

  void updateContext(WakeActivationContext next) {
    if (_disposed) return;
    final securityChanged =
        next.foreground != _context.foreground ||
        next.ownerUnlocked != _context.ownerUnlocked ||
        next.sessionActive != _context.sessionActive ||
        next.sessionGeneration != _context.sessionGeneration ||
        next.deviceVoiceAvailable != _context.deviceVoiceAvailable;
    _context = next;
    if (securityChanged) {
      ++_scopeVersion;
      _inFlight = null;
      _clearPending();
    } else if (!next.idle && _pending != null) {
      _clearPending();
      _recover();
    }
    unawaited(_wake.updateActivationScope(allowed: next.allowsScope));
  }

  bool _fresh(WakeWordEvent event) {
    final age = _now().difference(event.timestamp);
    final started = _wake.runStartedAt;
    return age <= maximumEventAge &&
        age >= const Duration(milliseconds: -500) &&
        started != null &&
        !event.timestamp.isBefore(started);
  }

  bool get _canActivate =>
      _context.allowsScope &&
      _context.idle &&
      _wake.optedIn &&
      _wake.explicitlyStarted &&
      !_wake.suspended &&
      !_wake.hasAudioOwner;

  void _onDetection(WakeWordEvent event) {
    if (_disposed) return;
    final id = event.eventId;
    final generation = event.generation;
    final validIdentity =
        id != null &&
        generation != null &&
        RegExp('^$generation:[0-9]+\$').hasMatch(id);
    if (!validIdentity ||
        !event.local ||
        generation != _wake.generation ||
        !_fresh(event)) {
      _recover();
      return;
    }
    if (!_seen.add(id)) {
      _recover();
      return;
    }
    _seenOrder.addLast(id);
    if (_seenOrder.length > 128) _seen.remove(_seenOrder.removeFirst());
    if (!_canActivate || _pending != null || _inFlight != null) {
      _recover();
      return;
    }
    final token = WakeActivationToken(
      event: event,
      sessionGeneration: _context.sessionGeneration,
      scopeVersion: _scopeVersion,
    );
    _pending = token;
    _expiry = Timer(maximumEventAge - _now().difference(event.timestamp), () {
      if (identical(_pending, token)) {
        _clearPending();
        _recover();
      }
    });
    notifyListeners();
    try {
      _openVoice();
    } catch (_) {
      _clearPending();
      _recover();
    }
  }

  /// The current, ready device Voice surface may consume a token exactly once.
  WakeActivationToken? consumeActivation({
    required bool canCapture,
    required bool surfaceIsCurrent,
  }) {
    final token = _pending;
    if (_disposed || token == null || !surfaceIsCurrent) return null;
    if (!canCapture ||
        !_canActivate ||
        !_fresh(token.event) ||
        token.scopeVersion != _scopeVersion ||
        token.sessionGeneration != _context.sessionGeneration ||
        token.event.generation != _wake.generation) {
      _clearPending();
      _recover();
      return null;
    }
    _pending = null;
    _expiry?.cancel();
    _expiry = null;
    _inFlight = token;
    notifyListeners();
    return token;
  }

  /// Native pause advances its generation during the acknowledged handoff.
  /// Once claimed, the token remains tied to the owner/scope, not that old
  /// native generation; the existing audio lease guards microphone ownership.
  bool isActivationCurrent(WakeActivationToken token) =>
      !_disposed &&
      identical(_inFlight, token) &&
      _context.allowsScope &&
      _context.idle &&
      token.scopeVersion == _scopeVersion &&
      token.sessionGeneration == _context.sessionGeneration &&
      _wake.optedIn &&
      _wake.explicitlyStarted;

  void completeActivation(WakeActivationToken token) {
    if (!identical(_inFlight, token)) return;
    _inFlight = null;
    _recover();
  }

  void _wakeChanged() {
    if (_disposed) return;
    final releasedAudio = _hadAudioOwner && !_wake.hasAudioOwner;
    _hadAudioOwner = _wake.hasAudioOwner;
    final token = _pending;
    if (!_wake.optedIn || !_wake.explicitlyStarted) _inFlight = null;
    if (token != null &&
        (!_wake.optedIn ||
            !_wake.explicitlyStarted ||
            !_context.allowsScope ||
            token.event.generation != _wake.generation)) {
      _clearPending();
      _recover();
    }
    // Returning to the foreground can precede cleanup of an old Voice surface.
    // Resume only that explicitly requested run once its old lease is released.
    if (releasedAudio &&
        _context.allowsScope &&
        _context.idle &&
        _wake.suspended &&
        _wake.optedIn &&
        _wake.explicitlyStarted &&
        _wake.canEnable &&
        _wake.errorCode == null) {
      unawaited(_wake.resume());
    }
  }

  void _recover() {
    if (!_disposed && _pending == null && _inFlight == null) {
      unawaited(_wake.recoverIgnoredDetection());
    }
  }

  void _clearPending() {
    _expiry?.cancel();
    _expiry = null;
    if (_pending == null) return;
    _pending = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    _subscription.cancel();
    _wake.removeListener(_wakeChanged);
    _pending = null;
    _inFlight = null;
    unawaited(_wake.updateActivationScope(allowed: false));
    super.dispose();
  }
}
