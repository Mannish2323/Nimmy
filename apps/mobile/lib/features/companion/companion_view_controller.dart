import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/nimmy_state.dart';

enum CompanionLoadState { loading, ready, failed }

@immutable
class CompanionRenderState {
  const CompanionRenderState({
    this.state = NimmyOrbState.idle,
    this.audioLevel,
    this.motionEnabled = false,
    this.active = false,
    this.powerSave = false,
  });

  final NimmyOrbState state;
  final double? audioLevel;
  final bool motionEnabled;
  final bool active;
  final bool powerSave;

  Map<String, Object> toNative() => {
    // These are rendering groups, never microphone/action authority.
    'state': switch (state) {
      NimmyOrbState.listening ||
      NimmyOrbState.recording ||
      NimmyOrbState.wakeDetected => 'listening',
      NimmyOrbState.transcribing ||
      NimmyOrbState.understanding ||
      NimmyOrbState.thinking ||
      NimmyOrbState.confirming ||
      NimmyOrbState.executing => 'thinking',
      NimmyOrbState.speaking => 'speaking',
      _ => 'idle',
    },
    'audioLevel': audioLevel?.isFinite == true
        ? audioLevel!.clamp(0.0, 1.0)
        : 0.0,
    'motionEnabled': motionEnabled,
    'active': active,
    'powerSave': powerSave,
  };
}

/// Owns one platform-view channel. No private records or action API is exposed.
class CompanionViewController extends ChangeNotifier {
  CompanionLoadState _loadState = CompanionLoadState.loading;
  CompanionRenderState _desired = const CompanionRenderState();
  MethodChannel? _channel;
  bool _disposed = false;

  CompanionLoadState get loadState => _loadState;
  bool get canInteract =>
      !_disposed && _loadState == CompanionLoadState.ready && _desired.active;

  Future<void> attach(int viewId) async {
    if (_disposed || _channel != null) return;
    final channel = MethodChannel('ai.nimmy.nimmy/companion/$viewId');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (_disposed || call.method != 'event') return;
      final arguments = call.arguments;
      if (arguments is! Map) return;
      switch (arguments['type']) {
        case 'ready':
          if (_loadState != CompanionLoadState.loading) return;
          _loadState = CompanionLoadState.ready;
          notifyListeners();
          await _invoke('update', _desired.toNative());
          return;
        case 'error':
          fail();
          return;
        case 'loading':
          // Loading cannot reset a completed/failed instance.
          return;
      }
    });
    await _invoke('update', _desired.toNative());
  }

  void update(CompanionRenderState next) {
    if (_disposed) return;
    final changed = !mapEquals(_desired.toNative(), next.toNative());
    _desired = next;
    if (changed &&
        _channel != null &&
        _loadState != CompanionLoadState.failed) {
      unawaited(_invoke('update', next.toNative()));
    }
  }

  Future<bool> rotate(double degrees) => _camera('rotate', degrees, -90, 90);

  Future<bool> zoom(double delta) => _camera('zoom', delta, -1, 1);

  Future<bool> resetView() async {
    if (!canInteract) return false;
    return _invoke('resetView');
  }

  Future<bool> _camera(
    String method,
    double value,
    double minimum,
    double maximum,
  ) async {
    if (!canInteract || !value.isFinite) return false;
    return _invoke(method, value.clamp(minimum, maximum));
  }

  Future<bool> _invoke(String method, [Object? arguments]) async {
    final channel = _channel;
    if (_disposed || channel == null) return false;
    try {
      final accepted = await channel.invokeMethod<bool>(method, arguments);
      if (_disposed) return false;
      // Native host pause can reject a queued camera command before Dart has
      // received its lifecycle event. That is an unaccepted interaction, not
      // evidence that the renderer failed. State updates remain the handshake.
      if (accepted != true && method == 'update') fail();
      return accepted == true;
    } catch (_) {
      if (!_disposed) fail();
      return false;
    }
  }

  void fail() {
    if (_disposed || _loadState == CompanionLoadState.failed) return;
    _loadState = CompanionLoadState.failed;
    notifyListeners();
  }

  Future<void> _disposeNative(MethodChannel channel) async {
    try {
      await channel.invokeMethod<bool>('dispose');
    } catch (_) {
      // PlatformView disposal remains the final native resource owner.
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final channel = _channel;
    _channel = null;
    channel?.setMethodCallHandler(null);
    if (channel != null) unawaited(_disposeNative(channel));
    super.dispose();
  }
}
