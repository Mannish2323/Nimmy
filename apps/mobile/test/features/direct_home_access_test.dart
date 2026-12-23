import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/auth/owner_lock_gate.dart';
import 'package:nimmy/features/settings/settings_screen.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_owner_session_platform.dart';

const _requiredLocked = OwnerAccessSnapshot(
  appLockEnabled: true,
  unlocked: false,
  foreground: true,
  phoneUnlocked: true,
);
const _requiredUnlocked = OwnerAccessSnapshot(
  appLockEnabled: true,
  unlocked: true,
  foreground: true,
  phoneUnlocked: true,
);

class _MountProbe extends StatefulWidget {
  const _MountProbe(this.onMount);
  final VoidCallback onMount;
  @override
  State<_MountProbe> createState() => _MountProbeState();
}

class _MountProbeState extends State<_MountProbe> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => const Text('HOME_WORKSPACE');
}

Future<Widget> _settingsApp(OwnerLockService owner) async {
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
  final auth = AuthService(client: null);
  await auth.initialize();
  final companion = CompanionSettingsController(
    store: InMemoryCompanionConfigStore(),
  );
  addTearDown(controller.dispose);
  addTearDown(auth.dispose);
  addTearDown(companion.dispose);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<NimmyController>.value(value: controller),
      ChangeNotifierProvider<AuthService>.value(value: auth),
      ChangeNotifierProvider<CompanionSettingsController>.value(
        value: companion,
      ),
      ChangeNotifierProvider<OwnerLockService?>.value(value: owner),
    ],
    child: MaterialApp(
      theme: JadugarTheme.magicalTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: OwnerLockGate(service: owner, child: const SettingsScreen()),
    ),
  );
}

void main() {
  test('Retry explicitly verifies a manually locked direct session', () async {
    final platform = FakeOwnerSessionPlatform(state: const OwnerAccessSnapshot(
      appLockEnabled: false, unlocked: false, foreground: true, phoneUnlocked: true,
    ));
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    await service.resume();
    expect(platform.authentications, 0);
    await service.retryAdmission();
    expect(platform.authentications, 1);
  });

  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('direct native admission needs no app credential request', () async {
    final platform = FakeOwnerSessionPlatform();
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    expect(service.unlocked, isTrue);
    expect(service.appLockEnabled, isFalse);
    expect(service.supportsAppLockPreference, isTrue);
    expect(platform.opens, 1);
    expect(platform.authentications, 0);
    expect(platform.changes, isEmpty);
  });

  test('failed policy initialization does not admit the workspace', () async {
    final platform = FakeOwnerSessionPlatform()
      ..opening = Completer<OwnerAccessSnapshot>();
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    final opening = service.initialize();
    platform.opening!.completeError(StateError('fixture policy read failure'));
    await expectLater(opening, throwsStateError);
    expect(service.unlocked, isFalse);
    expect(service.supportsAppLockPreference, isFalse);
  });

  test('app lock changes await the native persisted acknowledgement', () async {
    final platform = FakeOwnerSessionPlatform();
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    platform.changing = Completer<OwnerAccessSnapshot>();
    final enable = service.setAppLockEnabled(true);
    expect(service.authenticating, isTrue);
    expect(service.appLockEnabled, isFalse);
    expect(await service.setAppLockEnabled(true), isFalse);
    expect(platform.changes, [true]);
    platform.state = _requiredUnlocked;
    platform.changing!.complete(_requiredUnlocked);
    expect(await enable, isTrue);
    expect(service.appLockEnabled, isTrue);
    expect(service.authenticating, isFalse);
  });

  test(
    'failed preference write retains previous choice and shows recovery',
    () async {
      final platform = FakeOwnerSessionPlatform(state: _requiredUnlocked);
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      platform.changing = Completer<OwnerAccessSnapshot>();
      final disable = service.setAppLockEnabled(false);
      platform.changing!.completeError(
        PlatformException(code: 'LOCK_SAVE_FAILED'),
      );
      expect(await disable, isFalse);
      expect(service.appLockEnabled, isTrue);
      expect(service.unlocked, isTrue);
      expect(service.error, contains('not changed'));
      expect(
        platform.reads,
        1,
        reason: 'Refresh native admission after a rejected OS operation',
      );
    },
  );

  test(
    'owner closure invalidates delayed preference and foreground replies',
    () async {
      final platform = FakeOwnerSessionPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      platform.changing = Completer<OwnerAccessSnapshot>();
      final pending = service.setAppLockEnabled(true);
      await service.closeOwnerSession();
      platform.changing!.complete(_requiredUnlocked);
      expect(await pending, isFalse);
      await service.refresh();
      expect(service.unlocked, isFalse);
      expect(service.supportsAppLockPreference, isFalse);
      expect(platform.closes, 1);
      expect(platform.reads, 0);
    },
  );

  test('a delayed read cannot reopen a suspended workspace', () async {
    final platform = FakeOwnerSessionPlatform();
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    platform.reading = Completer<OwnerAccessSnapshot>();
    final pending = service.refresh();
    await service.suspend();
    platform.reading!.complete(FakeOwnerSessionPlatform.directState);
    await pending;
    expect(service.unlocked, isFalse);
  });

  test(
    'a delayed preference result cannot override the newer resume state',
    () async {
      final platform = FakeOwnerSessionPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      platform.changing = Completer<OwnerAccessSnapshot>();
      final enabling = service.setAppLockEnabled(true);
      await service.suspend();
      platform.state = const OwnerAccessSnapshot(
        appLockEnabled: true,
        unlocked: false,
        foreground: true,
        phoneUnlocked: true,
        stateVersion: 3,
      );
      await service.resume();
      platform.changing!.complete(
        const OwnerAccessSnapshot(
          appLockEnabled: true,
          unlocked: true,
          foreground: true,
          phoneUnlocked: true,
          stateVersion: 2,
        ),
      );
      expect(
        await enabling,
        isTrue,
        reason: 'The setting itself was accepted before backgrounding',
      );
      expect(service.appLockEnabled, isTrue);
      expect(
        service.unlocked,
        isFalse,
        reason: 'Old admission cannot override the newer locked state',
      );
    },
  );

  test(
    'native cleanup failure is retryable without reopening the owner',
    () async {
      final platform = FakeOwnerSessionPlatform();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      platform.closeFails = true;
      await expectLater(service.closeOwnerSession(), throwsStateError);
      expect(service.unlocked, isFalse);
      platform.closeFails = false;
      await service.closeOwnerSession();
      expect(platform.closes, 2);
      await service.refresh();
      expect(service.unlocked, isFalse);
    },
  );

  for (final enabled in [false, true]) {
    testWidgets(
      'background hides the workspace; returning ${enabled ? 'keeps app lock' : 'opens direct Home'}',
      (tester) async {
        addTearDown(
          () =>
              binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
        );
        final platform = FakeOwnerSessionPlatform(
          state: enabled
              ? _requiredUnlocked
              : FakeOwnerSessionPlatform.directState,
        );
        final service = OwnerLockService(platform: platform);
        addTearDown(service.dispose);
        await service.initialize();
        var stopped = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: OwnerLockGate(
              service: service,
              onLock: () => stopped++,
              child: const Scaffold(body: Text('HOME_WORKSPACE')),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('HOME_WORKSPACE'), findsOneWidget);
        // Android first reports inactive, while Flutter can still draw the
        // privacy cover. Hidden/paused then disable ordinary frame scheduling.
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        expect(service.unlocked, isFalse);
        await tester.pump();
        expect(find.text('HOME_WORKSPACE'), findsNothing);
        expect(stopped, 1);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(find.text('HOME_WORKSPACE'), findsNothing);
        expect(service.unlocked, isFalse);
        expect(stopped, 1);
        platform.state = enabled
            ? _requiredLocked
            : FakeOwnerSessionPlatform.directState;
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump();
        expect(
          find.text('HOME_WORKSPACE'),
          enabled ? findsNothing : findsOneWidget,
        );
        expect(
          platform.authentications,
          0,
          reason: 'Resume does not start a credential prompt',
        );
        expect(platform.changes, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('direct mode remains closed when the phone is locked', (
    tester,
  ) async {
    final platform = FakeOwnerSessionPlatform(
      state: const OwnerAccessSnapshot(
        appLockEnabled: false,
        unlocked: false,
        foreground: true,
        phoneUnlocked: false,
      ),
    );
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerLockGate(
          service: service,
          child: const Text('HOME_WORKSPACE'),
        ),
      ),
    );
    expect(find.text('HOME_WORKSPACE'), findsNothing);
    expect(find.text('Unlock your phone and return to Nimmy.'), findsOneWidget);
    await tester.pump();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(service.unlocked, isFalse);
    expect(platform.authentications, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final state in [AppLifecycleState.inactive, AppLifecycleState.paused]) {
    testWidgets(
      'mounting while already ${state.name} never mounts a stale admitted subtree',
      (tester) async {
        addTearDown(
          () =>
              binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
        );
        final platform = FakeOwnerSessionPlatform();
        final service = OwnerLockService(platform: platform);
        addTearDown(service.dispose);
        await service.initialize();
        binding.handleAppLifecycleStateChanged(state);
        var mounts = 0;
        // A paused binding ignores scheduleFrame, including pumpWidget's
        // request. Force this test-only attachment frame so it actually
        // exercises the gate rather than inspecting an unmounted app.
        binding.scheduleForcedFrame();
        await tester.pumpWidget(
          MaterialApp(
            home: OwnerLockGate(
              service: service,
              child: _MountProbe(() => mounts++),
            ),
          ),
        );
        expect(find.byType(OwnerLockGate), findsOneWidget);
        expect(mounts, 0);
        await tester.pump();
        expect(mounts, 0);
        expect(find.text('HOME_WORKSPACE'), findsNothing);
        expect(service.unlocked, isFalse);
        binding.scheduleForcedFrame();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'inactive credential handoff stays hidden until a fresh resumed admission',
    (tester) async {
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      final platform = FakeOwnerSessionPlatform(state: _requiredLocked)
        ..authentication = Completer<bool>();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: OwnerLockGate(
            service: service,
            child: const Text('HOME_WORKSPACE'),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Unlock Nimmy'));
      await tester.pump();
      expect(platform.authentications, 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(service.authenticating, isTrue);
      expect(find.text('HOME_WORKSPACE'), findsNothing);

      platform.state = const OwnerAccessSnapshot(
        appLockEnabled: true,
        unlocked: false,
        foreground: false,
        phoneUnlocked: true,
        stateVersion: 1,
      );
      platform.authentication!.complete(true);
      await tester.pump();
      expect(service.authenticating, isFalse);
      expect(service.error, isNull);
      expect(service.unlocked, isFalse);
      expect(find.text('HOME_WORKSPACE'), findsNothing);

      platform.reading = Completer<OwnerAccessSnapshot>();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('HOME_WORKSPACE'), findsNothing);
      expect(platform.reads, 3);
      platform.reading!.complete(
        const OwnerAccessSnapshot(
          appLockEnabled: true,
          unlocked: true,
          foreground: true,
          phoneUnlocked: true,
          stateVersion: 2,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('HOME_WORKSPACE'), findsOneWidget);
      expect(platform.authentications, 1);
      expect(platform.changes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a rejected lock change stays visible after Settings remounts', (
    tester,
  ) async {
    addTearDown(
      () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    final platform = FakeOwnerSessionPlatform();
    final service = OwnerLockService(platform: platform);
    addTearDown(service.dispose);
    await service.initialize();
    await tester.pumpWidget(await _settingsApp(service));
    await tester.pump();
    final toggle = find.widgetWithText(SwitchListTile, 'App lock');
    await tester.scrollUntilVisible(toggle, 300);
    await tester.pump();
    final oldSettings = tester.element(find.byType(SettingsScreen));
    platform.changing = Completer<OwnerAccessSnapshot>();
    await tester.tap(toggle);
    await tester.pump();
    expect(platform.changes, [true]);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(oldSettings.mounted, isFalse);
    platform.state = const OwnerAccessSnapshot(
      appLockEnabled: false,
      unlocked: false,
      foreground: false,
      phoneUnlocked: true,
      stateVersion: 1,
    );
    platform.changing!.completeError(
      PlatformException(code: 'OWNER_VERIFICATION_CANCELLED'),
    );
    await tester.pump();
    platform.state = const OwnerAccessSnapshot(
      appLockEnabled: false,
      unlocked: true,
      foreground: true,
      phoneUnlocked: true,
      stateVersion: 2,
    );
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const Key('app-lock-error')),
      300,
    );
    expect(find.textContaining('App lock was not changed'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'narrow large-text recovery keeps phone security controls reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final platform = FakeOwnerSessionPlatform(state: _requiredLocked)
        ..authentication = Completer<bool>();
      final service = OwnerLockService(platform: platform);
      addTearDown(service.dispose);
      await service.initialize();
      final unlock = service.unlock();
      platform.authentication!.completeError(
        PlatformException(code: 'DEVICE_NOT_SECURE'),
      );
      expect(await unlock, isFalse);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: OwnerLockGate(
            service: service,
            child: const Text('HOME_WORKSPACE'),
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Unlock Nimmy'));
      await tester.pump();
      await tester.ensureVisible(find.text('Phone security settings'));
      await tester.pump();
      await tester.tap(find.text('Phone security settings'));
      expect(platform.securitySettingsOpened, 1);
      expect(find.text('HOME_WORKSPACE'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('Android owner channel session correlation', () {
    const channel = MethodChannel('ai.nimmy.nimmy/owner_access');
    tearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    Map<String, Object> snapshot(int session, {bool phoneUnlocked = true}) => {
      'sessionId': session,
      'stateVersion': 0,
      'appLockEnabled': false,
      'unlocked': true,
      'foreground': true,
      'phoneUnlocked': phoneUnlocked,
    };

    test(
      'personal APK retry never starts a second phone verification',
      () async {
        final calls = <String>[];
        var admitted = false;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call.method);
          if (call.method == 'closeSession') return null;
          if (call.method == 'authenticate' ||
              call.method == 'setAppLockEnabled' ||
              call.method == 'lock') {
            fail('Personal phone-only mode must not invoke ${call.method}');
          }
          return {...snapshot(7), 'unlocked': admitted};
        });
        final service = OwnerLockService();
        addTearDown(service.dispose);
        await service.initialize();
        await service.retryAdmission();
        expect(await service.unlock(), isFalse);
        expect(await service.setAppLockEnabled(true), isFalse);
        expect(service.unlocked, isFalse);
        admitted = true;
        await service.retryAdmission();
        expect(service.unlocked, isTrue);
        expect(calls, isNot(contains('authenticate')));
        expect(calls, isNot(contains('setAppLockEnabled')));
        await service.closeOwnerSession();
      },
    );

    testWidgets(
      'slow native resume after a permission sheet restores Home without a PIN',
      (tester) async {
        final calls = <String>[];
        var admitted = true;
        var version = 1;
        var failNextRead = false;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call.method);
          if (call.method == 'closeSession') return null;
          if (call.method == 'readState' && failNextRead) {
            failNextRead = false;
            throw PlatformException(code: 'TEMPORARY_NATIVE_READ');
          }
          return {
            ...snapshot(7),
            'stateVersion': version,
            'unlocked': admitted,
            'foreground': admitted,
          };
        });
        final service = OwnerLockService();
        addTearDown(service.dispose);
        addTearDown(
          () =>
              binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
        );
        await service.initialize();
        var stops = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: OwnerLockGate(
              service: service,
              onLock: () => stops++,
              child: const Scaffold(body: Text('Home workspace')),
            ),
          ),
        );
        await tester.pump();
        final home = find.text('Home workspace');
        final original = tester.element(home);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(home, findsNothing);
        expect(stops, 1);
        admitted = false;
        version++;
        failNextRead = true;
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        for (final delay in [80, 160, 320, 640]) {
          await tester.pump(Duration(milliseconds: delay));
          expect(home, findsNothing);
          expect(find.text('Unlock Nimmy'), findsNothing);
        }
        // The previous 560 ms retry window would have discarded this route.
        admitted = true;
        version++;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(service.unlocked, isTrue);
        expect(tester.element(home), same(original));
        expect(stops, 1);
        expect(calls, isNot(contains('authenticate')));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await service.closeOwnerSession();
      },
    );

    testWidgets('personal APK locked phone shows only Android recovery, then retries Home',
        (tester) async {
      final methods = <String>[];
      var phoneReady = false;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'closeSession') return null;
        return {
          ...snapshot(7, phoneUnlocked: phoneReady),
          'unlocked': phoneReady,
          'stateVersion': phoneReady ? 2 : 1,
        };
      });
      final service = OwnerLockService();
      addTearDown(service.dispose);
      await service.initialize();
      await tester.pumpWidget(MaterialApp(home: OwnerLockGate(
        service: service, child: const Text('PRIVATE_HOME'),
      )));
      await tester.pump();
      for (final delay in [80, 160, 320, 640, 1000, 1000]) {
        await tester.pump(Duration(milliseconds: delay));
      }
      await tester.pump();
      expect(find.text('PRIVATE_HOME'), findsNothing);
      expect(find.text('Waiting for Android'), findsOneWidget);
      expect(find.text('Unlock Nimmy'), findsNothing);
      expect(find.text('Verify & turn off Nimmy app lock'), findsNothing);
      phoneReady = true;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('PRIVATE_HOME'), findsOneWidget);
      expect(methods, isNot(contains('authenticate')));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await service.closeOwnerSession();
    });

    testWidgets('personal APK hides but retains the admitted route across a sheet',
        (tester) async {
      final calls = <String>[];
      var phoneReady = true;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'closeSession') return null;
        return {...snapshot(7, phoneUnlocked: phoneReady), 'unlocked': phoneReady};
      });
      final service = OwnerLockService();
      addTearDown(service.dispose);
      addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      await service.initialize();
      var stops = 0;
      await tester.pumpWidget(MaterialApp(home: OwnerLockGate(
        service: service,
        onLock: () => stops++,
        child: const Scaffold(body: Text('Voice workspace')),
      )));
      await tester.pump();
      final voice = find.text('Voice workspace');
      final original = tester.element(voice);
      for (var i = 0; i < 3; i++) {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(voice, findsNothing);
        expect(service.unlocked, isFalse);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump();
        expect(tester.element(voice), same(original));
        expect(stops, i + 1);
      }
      await service.lock();
      expect(service.unlocked, isTrue);
      expect(calls, isNot(contains('authenticate')));
      expect(calls, isNot(contains('lock')));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(find.text('Voice workspace', skipOffstage: false), findsNothing);
      phoneReady = false;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      expect(voice, findsNothing);
      expect(service.unlocked, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await service.closeOwnerSession();
    });

    test(
      'old close carries only its own token after another owner opens',
      () async {
        final calls = <MethodCall>[];
        var next = 40;
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'openSession') return snapshot(++next);
          if (call.method == 'readState') {
            return snapshot(call.arguments['sessionId'] as int);
          }
          return null;
        });
        final old = AndroidOwnerUnlockPlatform();
        final current = AndroidOwnerUnlockPlatform();
        await old.openSession();
        await current.openSession();
        await old.closeSession();
        await current.readState();
        expect(calls[2].method, 'closeSession');
        expect(calls[2].arguments, {'sessionId': 41});
        expect(calls[3].arguments, {'sessionId': 42});
      },
    );

    test('malformed admission cannot claim an unlocked phone', () async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => snapshot(1, phoneUnlocked: false),
      );
      final platform = AndroidOwnerUnlockPlatform();
      await expectLater(
        platform.openSession(),
        throwsA(isA<PlatformException>()),
      );
    });
  });
}
