import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/auth/owner_lock_gate.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';

/// Only the operating-system authentication boundary is faked. The service and
/// gate under test are the production implementations.
class _ControlledOwnerPlatform implements OwnerUnlockPlatform {
  final requests = <Completer<bool>>[];
  int locks = 0;
  int settingsOpened = 0;
  bool failLock = false;

  @override
  Future<bool> authenticate() {
    final request = Completer<bool>();
    requests.add(request);
    return request.future;
  }

  @override
  Future<void> lock() async {
    locks++;
    if (failLock) throw PlatformException(code: 'TEST_NATIVE_LOCK_FAILURE');
  }

  @override
  Future<void> openSecuritySettings() async {
    settingsOpened++;
  }
}

class _PrivateProbe extends StatefulWidget {
  const _PrivateProbe({required this.onMount, required this.onDispose});
  final VoidCallback onMount;
  final VoidCallback onDispose;
  @override
  State<_PrivateProbe> createState() => _PrivateProbeState();
}

class _PrivateProbeState extends State<_PrivateProbe> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Text('PRIVATE_OWNER_CONTENT', key: Key('private_owner_content')),
  );
}

void main() {
  test(
    'late successful authentication cannot unlock after an explicit lock',
    () async {
      final platform = _ControlledOwnerPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      expect(service.unlocked, isFalse);

      final stale = service.unlock();
      expect(service.authenticating, isTrue);
      await service.lock();
      platform.requests.single.complete(true);
      expect(await stale, isFalse);
      expect(service.unlocked, isFalse);
      expect(service.authenticating, isFalse);

      // A later explicit verification still works; stale cleanup must not poison it.
      final fresh = service.unlock();
      platform.requests.last.complete(true);
      expect(await fresh, isTrue);
      expect(service.unlocked, isTrue);
    },
  );

  test(
    'cancelled or failed authentication remains locked and can be retried',
    () async {
      final platform = _ControlledOwnerPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      final cancelled = service.unlock();
      platform.requests.last.complete(false);
      expect(await cancelled, isFalse);
      expect(service.unlocked, isFalse);
      expect(service.error, isNotEmpty);

      final failed = service.unlock();
      platform.requests.last.completeError(
        PlatformException(code: 'DEVICE_NOT_SECURE'),
      );
      expect(await failed, isFalse);
      expect(service.unlocked, isFalse);
      expect(service.authenticating, isFalse);

      final retried = service.unlock();
      platform.requests.last.complete(true);
      expect(await retried, isTrue);
      expect(service.error, isNull);
    },
  );

  test(
    'disposing an owner session invalidates its pending verification',
    () async {
      final platform = _ControlledOwnerPlatform();
      final service = OwnerLockService(platform: platform);
      final pending = service.unlock();
      service.dispose();
      platform.requests.single.complete(true);
      expect(await pending, isFalse);
      expect(service.unlocked, isFalse);
    },
  );

  testWidgets(
    'background lock removes the private subtree even if native lock fails',
    (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final platform = _ControlledOwnerPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      var mountedPrivate = 0;
      var disposedPrivate = 0;
      var onLockCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: OwnerLockGate(
            service: service,
            onLock: () => onLockCalls++,
            child: _PrivateProbe(
              onMount: () => mountedPrivate++,
              onDispose: () => disposedPrivate++,
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('private_owner_content')), findsNothing);
      expect(
        mountedPrivate,
        0,
        reason:
            'Locked content must not merely be obscured; it must be absent.',
      );
      expect(
        platform.requests,
        isEmpty,
        reason: 'Verification needs an explicit user action.',
      );

      await tester.tap(find.text('Unlock Nimmy'));
      await tester.pump();
      platform.requests.single.complete(true);
      await tester.pump();
      expect(find.byKey(const Key('private_owner_content')), findsOneWidget);
      expect(mountedPrivate, 1);

      platform.failLock = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(service.unlocked, isFalse);
      expect(find.byKey(const Key('private_owner_content')), findsNothing);
      expect(disposedPrivate, 1);
      expect(onLockCalls, 1);
      expect(platform.locks, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byKey(const Key('private_owner_content')), findsNothing);
      expect(
        platform.requests,
        hasLength(1),
        reason:
            'Returning to the app must not automatically accept a previous unlock.',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'replacing the owner service cannot expose the old unlocked subtree',
    (tester) async {
      final oldPlatform = _ControlledOwnerPlatform();
      final oldService = OwnerLockService(platform: oldPlatform);
      final newPlatform = _ControlledOwnerPlatform();
      final newService = OwnerLockService(platform: newPlatform);
      addTearDown(oldService.dispose);
      addTearDown(newService.dispose);
      Widget gate(OwnerLockService service) => MaterialApp(
        home: OwnerLockGate(
          service: service,
          child: const Scaffold(body: Text('PRIVATE_OWNER_CONTENT')),
        ),
      );
      final unlockOld = oldService.unlock();
      oldPlatform.requests.single.complete(true);
      await unlockOld;
      await tester.pumpWidget(gate(oldService));
      expect(find.text('PRIVATE_OWNER_CONTENT'), findsOneWidget);

      await tester.pumpWidget(gate(newService));
      expect(find.text('PRIVATE_OWNER_CONTENT'), findsNothing);
      await oldService.lock();
      final lateOldUnlock = oldService.unlock();
      oldPlatform.requests.last.complete(true);
      await lateOldUnlock;
      await tester.pump();
      expect(newService.unlocked, isFalse);
      expect(find.text('PRIVATE_OWNER_CONTENT'), findsNothing);
      expect(newPlatform.requests, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
