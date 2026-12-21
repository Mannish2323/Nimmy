import 'package:flutter/widgets.dart';

import '../../services/auth/owner_lock_service.dart';

/// Android can return a permission result before the Activity has resumed.
/// The caller also invalidates its request on stop, route exit or background.
Future<bool> microphoneAdmitted(
  OwnerLockService? access,
  bool Function() current,
) async {
  for (var attempt = 0; attempt <= 20; attempt++) {
    if (!current()) return false;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        (access == null || access.unlocked)) {
      return true;
    }
    if (attempt < 20) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
  return false;
}
