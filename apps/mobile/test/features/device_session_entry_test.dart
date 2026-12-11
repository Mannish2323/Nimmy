import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/auth/owner_lock_gate.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';

class _DevicePlatform implements OwnerUnlockPlatform {
  int opens = 0, locks = 0;
  bool accept = true;
  @override
  Future<bool> authenticate() async {
    opens++;
    return accept;
  }
  @override
  Future<void> lock() async { locks++; }
  @override
  Future<void> openSecuritySettings() async {}
}

void main() {
  testWidgets('device session opens Home without a separate PIN screen', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final platform = _DevicePlatform();
    final lock = OwnerLockService(platform: platform, useDeviceSession: true);
    addTearDown(lock.dispose);
    await tester.pumpWidget(MaterialApp(
      home: OwnerLockGate(service: lock, child: const Scaffold(body: Text('Home workspace'))),
    ));
    await tester.pumpAndSettle();
    expect(platform.opens, 1);
    expect(find.text('Home workspace'), findsOneWidget);
    expect(find.text('Use your fingerprint or phone PIN.'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(lock.unlocked, isFalse);
    expect(find.text('Home workspace'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(platform.opens, 2);
    expect(find.text('Home workspace'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a denied device session does not expose the workspace', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final platform = _DevicePlatform()..accept = false;
    final lock = OwnerLockService(platform: platform, useDeviceSession: true);
    addTearDown(lock.dispose);
    await tester.pumpWidget(MaterialApp(
      home: OwnerLockGate(service: lock, child: const Scaffold(body: Text('Private workspace'))),
    ));
    await tester.pumpAndSettle();
    expect(platform.opens, 1);
    expect(find.text('Private workspace'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
