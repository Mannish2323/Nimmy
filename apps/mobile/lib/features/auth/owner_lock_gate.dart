import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/auth/owner_lock_service.dart';
import '../nimmy_orb/aurora_bloom_orb.dart' show NimmyStartupJelly;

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
  Timer? _admissionRetry;
  static const _phoneAdmissionDelays = [80, 160, 320, 640, 1000, 1000];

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

  bool _currentAdmission(int generation, OwnerLockService service) =>
      mounted &&
      generation == _syncGeneration &&
      identical(service, widget.service);

  Future<void> _reconcile(int generation) async {
    _admissionRetry?.cancel();
    final service = widget.service;
    if (_foreground) {
      await service.resume();
      _finishOrRetry(generation, service, 0);
    } else {
      await service.suspend();
      if (!_currentAdmission(generation, service)) return;
      _awaitingAdmission = false;
      _changed();
    }
  }

  void _finishOrRetry(int generation, OwnerLockService service, int attempt) {
    if (!_currentAdmission(generation, service) || !_foreground) return;
    // Flutter can resume before an Android permission dialog/keyguard has
    // completely returned. Wait for real native admission, never authenticate.
    // Cancel the timer on background, owner replacement or disposal.
    if (service.phoneOnly &&
        !service.unlocked &&
        attempt < _phoneAdmissionDelays.length) {
      _admissionRetry = Timer(
        Duration(milliseconds: _phoneAdmissionDelays[attempt]),
        () async {
          if (!_currentAdmission(generation, service) || !_foreground) return;
          await service.refresh();
          _finishOrRetry(generation, service, attempt + 1);
        },
      );
      return;
    }
    _awaitingAdmission = false;
    _covered = false;
    _changed();
  }

  @override
  void didUpdateWidget(covariant OwnerLockGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _admissionRetry?.cancel();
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
    _admissionRetry?.cancel();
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
    if (!_foreground && widget.service.phoneOnly) {
      return const ColoredBox(color: Color(0xFF131124));
    }
    if (widget.service.phoneOnly && _awaitingAdmission) {
      return const ColoredBox(
        color: Color(0xFF131124),
        child: Center(child: NimmyStartupJelly()),
      );
    }
    if (!widget.service.appLockEnabled &&
        _foreground &&
        _awaitingAdmission &&
        (widget.service.unlocked || widget.service.checkingDirectAccess)) {
      return const ColoredBox(
        color: Color(0xFF161428),
        child: Center(child: CircularProgressIndicator()),
      );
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
                    const Icon(
                      Icons.shield_moon_outlined,
                      size: 48,
                      color: Color(0xFFBDAAFF),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      widget.service.phoneOnly
                          ? 'Waiting for Android'
                          : widget.service.appLockEnabled
                          ? 'Nimmy is locked'
                          : 'Open Nimmy',
                      style: const TextStyle(fontSize: 24),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.service.phoneOnly || !widget.service.appLockEnabled
                          ? 'Unlock your phone and return to Nimmy.'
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
                      onPressed:
                          widget.service.authenticating || _awaitingAdmission
                          ? null
                          : widget.service.appLockEnabled &&
                                !widget.service.phoneOnly
                          ? widget.service.unlock
                          : widget.service.retryAdmission,
                      child: Text(
                        _awaitingAdmission
                            ? 'Checking access…'
                            : widget.service.authenticating
                            ? 'Verifying…'
                            : widget.service.appLockEnabled &&
                                  !widget.service.phoneOnly
                            ? 'Unlock Nimmy'
                            : 'Retry',
                      ),
                    ),
                    if (!widget.service.phoneOnly &&
                        widget.service.supportsAppLockPreference &&
                        widget.service.appLockEnabled)
                      TextButton(
                        onPressed:
                            !_foreground ||
                                _awaitingAdmission ||
                                widget.service.authenticating
                            ? null
                            : () async {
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
