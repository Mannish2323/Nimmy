import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/bootstrap/app_bootstrap.dart';
import 'package:nimmy/core/config/app_config.dart';
import 'package:nimmy/core/router/app_router.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/main.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

import '../helpers/fake_owner_session_platform.dart';

class _OwnerPlatform implements OwnerUnlockPlatform {
  final authentication = Completer<bool>();
  @override
  Future<bool> authenticate() => authentication.future;
  @override
  Future<void> lock() async {}
  @override
  Future<void> openSecuritySettings() async {}
}

class _UnavailableWakePlatform extends Fake implements WakeWordPlatform {
  @override
  Stream<WakeWordEvent> get events => const Stream.empty();
  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();
  @override
  Future<WakeWordOperationResult> stop() async => const WakeWordOperationResult(
    success: true,
    status: WakeWordStatus.stopped,
    audioReleased: true,
  );
}

Future<AppBootstrap> _bootstrap(OwnerLockService owner) async {
  final repository = InMemoryNimmyRepository();
  await repository.initialize();
  final controller = NimmyController(
    repository: repository,
    intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
    toolRegistry: ToolRegistry(
      repository: repository,
      reminderScheduler: NoopReminderScheduler(),
    ),
  );
  await controller.initialize();
  final wake = WakeWordService(platform: _UnavailableWakePlatform());
  final bootstrap = AppBootstrap(
    config: const AppConfig(
      supabaseUrl: '',
      supabaseAnonKey: '',
      aiBaseUrl: '',
      defaultTimezone: 'Asia/Kolkata',
    ),
    controller: controller,
    authService: AuthService(client: null),
    voiceService: VoiceService(),
    permissionService: PermissionService(),
    wakeWordService: wake,
    ownerLock: owner,
  );
  addTearDown(owner.dispose);
  addTearDown(wake.dispose);
  addTearDown(controller.dispose);
  addTearDown(bootstrap.authService.dispose);
  addTearDown(bootstrap.companionSettings.dispose);
  return bootstrap;
}

void main() {
  test(
    'cold router entry is Home, without a splash or repeated onboarding',
    () {
      expect(
        NimmyRouter.router.routeInformationProvider.value.uri.path,
        '/home',
      );
    },
  );

  testWidgets(
    'default app reaches real Home without app authentication or wake start',
    (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final platform = FakeOwnerSessionPlatform();
      final owner = OwnerLockService(platform: platform);
      await owner.initialize();
      final bootstrap = await _bootstrap(owner);
      NimmyRouter.router.go('/home');
      await tester.pumpWidget(NimmyApp(bootstrap: bootstrap));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
      expect(find.text('Talk to Nimmy'), findsOneWidget);
      expect(find.text('Unlock Nimmy'), findsNothing);
      expect(NimmyRouter.router.state.uri.path, '/home');
      expect(platform.authentications, 0);
      expect(platform.changes, isEmpty);
      expect(bootstrap.wakeWordService.explicitlyStarted, isFalse);
      expect(bootstrap.voiceService.isListening, isFalse);
      // Conceal during Android's inactive transition, before hidden/paused
      // disable normal rendering in Flutter's scheduler.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(owner.unlocked, isFalse);
      await tester.pump();
      expect(find.text('Talk to Nimmy'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(find.text('Talk to Nimmy'), findsNothing);
      expect(owner.unlocked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Talk to Nimmy'), findsOneWidget);
      expect(platform.authentications, 0);
      expect(bootstrap.wakeWordService.explicitlyStarted, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('production app starts with a real owner lock and unlocks', (
    tester,
  ) async {
    // Exercise NimmyApp's real provider composition. Older shell tests supplied
    // a null ownerLock and therefore missed the debug APK startup assertion.
    final platform = _OwnerPlatform();
    final owner = OwnerLockService(platform: platform);
    final bootstrap = await _bootstrap(owner);
    NimmyRouter.router.go('/home');
    await tester.pumpWidget(NimmyApp(bootstrap: bootstrap));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Unlock Nimmy'), findsOneWidget);
    expect(find.text('Talk to Nimmy'), findsNothing);
    await tester.tap(find.text('Unlock Nimmy'));
    await tester.pump();
    expect(find.text('Talk to Nimmy'), findsNothing);
    platform.authentication.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(owner.unlocked, isTrue);
    expect(find.text('Talk to Nimmy'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
