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
  late bool _foreground;
  late bool _awaitingAdmission;
  int _syncGeneration = 0;
  bool _covered = false;

  // Android onPause is reported as inactive, before hidden/paused. Conceal
  // private content then too; the service preserves pending OS verification.
  bool _isForeground(AppLifecycleState? state) =>
      state == null || state == AppLifecycleState.resumed;

  bool get _showPrivate =>
      _foreground && !_awaitingAdmission && widget.service.unlocked;
  @override
  void initState() {
    super.initState();
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    _awaitingAdmission = widget.service.supportsAppLockPreference;
    _wasUnlocked = _showPrivate;
    WidgetsBinding.instance.addObserver(this);
    widget.service.addListener(_changed);
    _queueReconcile();
  }

  void _changed() {
    final admitted = _showPrivate;
    if (_wasUnlocked && !admitted) widget.onLock?.call();
    _wasUnlocked = admitted;
    if (mounted) setState(() {});
  }

  void _queueReconcile() {
    final generation = ++_syncGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _syncGeneration) {
        unawaited(_reconcile(generation));
      }
    });
  }

  Future<void> _reconcile(int generation) async {
    final service = widget.service;
    if (_foreground) {
      await service.resume();
      // The Activity may still be returning from a permission sheet.
      for (final delay in const [80, 160, 320]) {
        if (!mounted || generation != _syncGeneration || !service.phoneOnly ||
            service.unlocked || service.error != null) {
          break;
        }
        await Future<void>.delayed(Duration(milliseconds: delay));
        if (!mounted || generation != _syncGeneration || !_foreground) return;
        await service.refresh();
      }
    } else {
      await service.suspend();
    }
    if (!mounted ||
        generation != _syncGeneration ||
        !identical(service, widget.service)) {
      return;
    }
    _awaitingAdmission = false;
    if (_foreground) _covered = false;
    _changed();
  }

  @override
  void didUpdateWidget(covariant OwnerLockGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _covered = false;
      oldWidget.service.removeListener(_changed);
      _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
      _awaitingAdmission = widget.service.supportsAppLockPreference;
      _wasUnlocked = _showPrivate;
      widget.service.addListener(_changed);
      _queueReconcile();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Preserve an already admitted route behind a short Android permission
    // sheet. A real background transition, service change or failed read
    // tears it down. Never mount a private route before the first admission.
    if (state == AppLifecycleState.inactive) {
      _covered = widget.service.phoneOnly && (_showPrivate || _covered);
    } else if (state != AppLifecycleState.resumed) {
      _covered = false;
    }
    _foreground = _isForeground(state);
    _awaitingAdmission =
        _foreground && widget.service.supportsAppLockPreference;
    _changed();
    unawaited(_reconcile(++_syncGeneration));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.service.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.service.phoneOnly && (_showPrivate || _covered)) {
      return ColoredBox(
        color: const Color(0xFF131124),
        child: Offstage(
          offstage: !_showPrivate,
          child: TickerMode(
            enabled: _showPrivate,
            child: ExcludeFocus(excluding: !_showPrivate, child: widget.child),
          ),
        ),
      );
    }
    if (_showPrivate) return widget.child;
    if (widget.service.phoneOnly && (!_foreground || _awaitingAdmission)) {
      return const ColoredBox(color: Color(0xFF131124));
    }
    if (!widget.service.appLockEnabled && _foreground && _awaitingAdmission &&
        (widget.service.unlocked || widget.service.checkingDirectAccess)) {
      return const ColoredBox(color: Color(0xFF161428),
        child: Center(child: CircularProgressIndicator()));
    }
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.shield_moon_outlined, size: 48, color: Color(0xFFBDAAFF)),
                    const SizedBox(height: 20),
                    Text(
                      widget.service.appLockEnabled
                          ? 'Nimmy is locked'
                          : 'Open Nimmy',
                      style: const TextStyle(fontSize: 24),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.service.appLockEnabled
                          ? 'Use your fingerprint or phone PIN.'
                          : 'Unlock your phone and return to Nimmy.',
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
                      onPressed:
                          widget.service.authenticating || _awaitingAdmission
                          ? null
                          : widget.service.appLockEnabled
                          ? widget.service.unlock
                          : widget.service.retryAdmission,
                      child: Text(
                        _awaitingAdmission
                            ? 'Checking access…'
                            : widget.service.authenticating
                            ? 'Verifying…'
                            : widget.service.appLockEnabled
                            ? 'Unlock Nimmy'
                            : 'Retry',
                      ),
                    ),
                    if (widget.service.supportsAppLockPreference &&
                        widget.service.appLockEnabled)
                      TextButton(
                        onPressed: !_foreground || _awaitingAdmission ||
                            widget.service.authenticating ? null : () async {
                          await widget.service.setAppLockEnabled(false);
                        },
                        child: const Text('Verify & turn off Nimmy app lock'),
                      ),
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
      ),
    );
  }
}
