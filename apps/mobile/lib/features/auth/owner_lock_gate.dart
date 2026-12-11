import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/auth/owner_lock_service.dart';

class OwnerLockGate extends StatefulWidget {
  const OwnerLockGate({
    super.key,
    required this.service,
    required this.child,
    this.onLock,
  });
  final OwnerLockService service;
  final Widget child;
  final VoidCallback? onLock;
  @override
  State<OwnerLockGate> createState() => _OwnerLockGateState();
}

class _OwnerLockGateState extends State<OwnerLockGate>
    with WidgetsBindingObserver {
  late bool _wasUnlocked;
  bool _foreground = false;
  bool _manuallyHidden = false;
  bool _openingScheduled = false;
  bool _attemptedOpen = false;

  void _scheduleDeviceOpen() {
    if (!widget.service.useDeviceSession ||
        !_foreground || _manuallyHidden || _openingScheduled ||
        widget.service.unlocked || widget.service.authenticating) return;
    _openingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openingScheduled = false;
      if (!mounted || !_foreground || _manuallyHidden ||
          widget.service.unlocked || widget.service.authenticating) return;
      setState(() => _attemptedOpen = true);
      unawaited(widget.service.unlock());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    _wasUnlocked = widget.service.unlocked;
    WidgetsBinding.instance.addObserver(this);
    widget.service.addListener(_changed);
    _foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _scheduleDeviceOpen();
  }

  void _changed() {
    if (_wasUnlocked && !widget.service.unlocked) {
      if (_foreground) _manuallyHidden = true;
      widget.onLock?.call();
    }
    if (widget.service.unlocked) _manuallyHidden = false;
    _wasUnlocked = widget.service.unlocked;
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant OwnerLockGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      oldWidget.service.removeListener(_changed);
      _wasUnlocked = widget.service.unlocked;
      widget.service.addListener(_changed);
      _manuallyHidden = false;
      _attemptedOpen = false;
      _scheduleDeviceOpen();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _scheduleDeviceOpen();
    final boundary = state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        (widget.service.useDeviceSession && state == AppLifecycleState.hidden);
    if (boundary &&
        (widget.service.useDeviceSession
            ? (widget.service.unlocked || widget.service.authenticating)
            : !widget.service.authenticating)) {
      unawaited(widget.service.lock());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.service.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.service.unlocked) return widget.child;
    final deviceSession = widget.service.useDeviceSession;
    if (deviceSession && !_manuallyHidden &&
        (!_attemptedOpen || widget.service.authenticating)) {
      return const Scaffold(
        backgroundColor: Color(0xFF08151B),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 48),
                  const SizedBox(height: 20),
                  Text(
                    deviceSession ? 'Nimmy is paused' : 'Nimmy is locked',
                    style: const TextStyle(fontSize: 24),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    deviceSession
                        ? 'Open Nimmy on your unlocked phone. No separate app password.'
                        : 'Use your fingerprint or phone PIN.',
                    textAlign: TextAlign.center,
                  ),
                  if (widget.service.error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        widget.service.error!,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: widget.service.authenticating
                        ? null
                        : widget.service.unlock,
                    child: Text(
                      widget.service.authenticating
                          ? 'Verifying…'
                          : deviceSession ? 'Continue' : 'Unlock Nimmy',
                    ),
                  ),
                  if (!deviceSession)
                    TextButton(
                      onPressed: widget.service.openSecuritySettings,
                      child: const Text('Phone security settings'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
