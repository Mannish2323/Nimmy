import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';

import '../helpers/fake_owner_session_platform.dart';

void main() {
  for (final admitted in [true, false]) {
    test('device admission follows native phone state ($admitted)', () async {
      final platform = FakeOwnerSessionPlatform(
        state: OwnerAccessSnapshot(
          appLockEnabled: false,
          unlocked: admitted,
          foreground: true,
          phoneUnlocked: admitted,
        ),
      );
      final lock = OwnerLockService(platform: platform);
      addTearDown(lock.dispose);
      await lock.initialize();
      expect(platform.opens, 1);
      expect(platform.authentications, 0);
      expect(lock.unlocked, admitted);
    });
  }
}
