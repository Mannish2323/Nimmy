import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../auth/owner_lock_service.dart';
import 'livekit_voice_service.dart';
import 'voice_service.dart';
import 'wake_activation_coordinator.dart';
import 'wake_word_service.dart';

/// Lives above the router's pages, including Home and an already open Voice page.
class WakeActivationScope extends StatefulWidget {
  const WakeActivationScope({
    super.key,
    required this.wake,
    required this.controller,
    required this.ownerLock,
    required this.voice,
    required this.router,
    required this.child,
  });
  final WakeWordService wake;
  final NimmyController controller;
  final OwnerLockService? ownerLock;
  final VoiceGateway voice;
  final GoRouter router;
  final Widget child;
  @override
  State<WakeActivationScope> createState() => _WakeActivationScopeState();
}

class _WakeActivationScopeState extends State<WakeActivationScope>
    with WidgetsBindingObserver {
  late final WakeActivationCoordinator _coordinator;
  late bool _foreground;
  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _coordinator = WakeActivationCoordinator(
      wake: widget.wake,
      openVoice: _openVoice,
    );
    WidgetsBinding.instance.addObserver(this);
    widget.ownerLock?.addListener(_sync);
    widget.controller.addListener(_sync);
    widget.router.routerDelegate.addListener(_sync);
    _sync();
    unawaited(widget.wake.initialize());
  }

  void _sync() {
    final uri = _currentUri;
    final cloudPage =
        uri.path == '/voice' && uri.queryParameters['transport'] == 'livekit';
    _coordinator.updateContext(
      WakeActivationContext(
        foreground: _foreground,
        ownerUnlocked: widget.ownerLock?.unlocked == true,
        sessionActive: widget.controller.sessionActive,
        sessionGeneration: widget.controller.sessionGeneration,
        idle: !widget.controller.isBusy && !widget.controller.isExecuting,
        deviceVoiceAvailable:
            widget.voice is! LiveKitVoiceService && !cloudPage,
      ),
    );
  }

  void _openVoice() {
    if (!mounted) return;
    final uri = _currentUri;
    if (uri.path == '/voice') return;
    // A fresh device-voice route only. Never opt the owner into a cloud session.
    unawaited(widget.router.push<void>('/voice'));
  }

  // An imperative push may leave routeInformationProvider at the underlying
  // Home URI. Delegate state identifies the actual top Voice/cloud page.
  Uri get _currentUri =>
      widget.router.routerDelegate.currentConfiguration.isEmpty
      ? widget.router.routeInformationProvider.value.uri
      : widget.router.state.uri;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ownerLock?.removeListener(_sync);
    widget.controller.removeListener(_sync);
    widget.router.routerDelegate.removeListener(_sync);
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<WakeActivationCoordinator>.value(
        value: _coordinator,
        child: widget.child,
      );
}
