import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';

import '../helpers/fake_owner_session_platform.dart';

const admitted = OwnerAccessSnapshot(
  appLockEnabled: false,
  unlocked: true,
  foreground: true,
  phoneUnlocked: true,
  stateVersion: 4,
);

const oldState = OwnerAccessSnapshot(
  appLockEnabled: false,
  unlocked: false,
  foreground: false,
  phoneUnlocked: false,
  stateVersion: 3,
);

void main() {
  test(
    'a stale resume cannot restore cached access before a fresh read',
    () async {
      final platform = FakeOwnerSessionPlatform(state: admitted);
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      expect(service.unlocked, isTrue);
      await service.suspend();
      platform.state = oldState;
      await service.resume();
      expect(service.unlocked, isFalse);
      platform.state = admitted;
      await service.retryAdmission();
      expect(service.unlocked, isTrue);
      expect(platform.authentications, 0);
    },
  );

  test('a stale refresh cannot undo a manual lock', () async {
    final platform = FakeOwnerSessionPlatform(state: admitted);
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    await service.lock();
    platform.state = oldState;
    await service.refresh();
    expect(service.unlocked, isFalse);
    expect(platform.locks, 1);
    expect(platform.authentications, 0);
  });
}
