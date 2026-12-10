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
  @override
  void initState() {
    super.initState();
    _wasUnlocked = widget.service.unlocked;
    WidgetsBinding.instance.addObserver(this);
    widget.service.addListener(_changed);
  }

  void _changed() {
    if (_wasUnlocked && !widget.service.unlocked) widget.onLock?.call();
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
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        !widget.service.authenticating) {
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
                  const Text(
                    'Your Nimmy. Your space.',
                    style: TextStyle(fontSize: 24),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Verify the device owner to open private data.',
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
                          : 'Unlock Nimmy',
                    ),
                  ),
                  TextButton(
                    onPressed: widget.service.openSecuritySettings,
                    child: const Text('Device security settings'),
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
