import 'dart:async';

import 'package:nimmy/services/auth/owner_lock_service.dart';

/// Replaces only native replies. The production service/gate owns Dart policy.
class FakeOwnerSessionPlatform implements OwnerSessionPlatform {
  FakeOwnerSessionPlatform({this.state = directState});
  static const directState = OwnerAccessSnapshot(
    appLockEnabled: false,
    unlocked: true,
    foreground: true,
    phoneUnlocked: true,
  );
  OwnerAccessSnapshot state;
  Completer<OwnerAccessSnapshot>? opening, reading, changing;
  Completer<bool>? authentication;
  final changes = <bool>[];
  int opens = 0, reads = 0, authentications = 0, locks = 0, closes = 0;
  bool closeFails = false;
  int securitySettingsOpened = 0;

  @override
  Future<OwnerAccessSnapshot> openSession() async {
    opens++;
    final pending = opening;
    if (pending != null) return pending.future;
    return state;
  }

  @override
  Future<OwnerAccessSnapshot> readState() async {
    reads++;
    final pending = reading;
    if (pending != null) return pending.future;
    return state;
  }

  @override
  Future<OwnerAccessSnapshot> setAppLockEnabled(bool enabled) async {
    changes.add(enabled);
    final pending = changing;
    if (pending != null) return pending.future;
    return state;
  }

  @override
  Future<bool> authenticate() async {
    authentications++;
    final pending = authentication;
    if (pending != null) return pending.future;
    return false;
  }

  @override
  Future<void> lock() async {
    locks++;
  }

  @override
  Future<void> closeSession() async {
    closes++;
    if (closeFails) throw StateError('fixture close rejection');
  }

  @override
  Future<void> openSecuritySettings() async {
    securitySettingsOpened++;
  }
}
