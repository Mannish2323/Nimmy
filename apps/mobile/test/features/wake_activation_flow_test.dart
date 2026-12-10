import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/voice/voice_screen.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_activation_scope.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

import '../helpers/fake_wake_word_platform.dart';

class _OwnerPlatform implements OwnerUnlockPlatform {
  @override
  Future<bool> authenticate() async => true;
  @override
  Future<void> lock() async {}
  @override
  Future<void> openSecuritySettings() async {}
}

class _Voice implements VoiceGateway {
  int starts = 0, cancels = 0;
  bool listening = false, requestedOnDevice = false;
  @override
  bool get isListening => listening;
  @override
  Future<VoiceCaptureStartResult> startCommandCapture({
    required TranscriptCallback onTranscript,
    required VoiceCaptureErrorCallback onError,
    required VoiceCaptureStatusCallback onStatus,
    VoiceSoundLevelCallback? onSoundLevel,
    bool onDevice = false,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 2),
  }) async {
    starts++;
    requestedOnDevice = onDevice;
    listening = true;
    return const VoiceCaptureStartResult(VoiceCaptureStartStatus.started);
  }

  @override
  Future<void> cancelListening() async {
    cancels++;
    listening = false;
  }

  @override
  Future<void> stopListening() async {
    listening = false;
  }

  @override
  Future<bool> speak(String text) async => false;
  @override
  Future<bool> stopSpeaking() async => true;
  @override
  Future<void> shutdown() async {
    listening = false;
  }
}

class _Environment {
  _Environment(this.platform, this.wake, this.voice, this.lock, this.router);
  final FakeWakeWordPlatform platform;
  final WakeWordService wake;
  final _Voice voice;
  final OwnerLockService lock;
  final GoRouter router;
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

Future<_Environment> _open(
  WidgetTester tester, {
  String initial = '/home',
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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
  final platform = FakeWakeWordPlatform();
  final wake = WakeWordService(platform: platform);
  await wake.initialize();
  final voice = _Voice();
  final lock = OwnerLockService(platform: _OwnerPlatform());
  await lock.unlock();
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('Home fixture')),
      ),
      GoRoute(path: '/voice', builder: (_, _) => const VoiceScreen()),
    ],
  );
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<NimmyController>.value(value: controller),
        ChangeNotifierProvider<WakeWordService>.value(value: wake),
        Provider<VoiceGateway>.value(value: voice),
        Provider<PermissionService>.value(value: PermissionService()),
      ],
      child: MaterialApp.router(
        theme: JadugarTheme.magicalTheme,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: WakeActivationScope(
            wake: wake,
            controller: controller,
            ownerLock: lock,
            voice: voice,
            router: router,
            child: child!,
          ),
        ),
      ),
    ),
  );
  await _frames(tester);
  addTearDown(() async {
    if (platform.pauseGate != null && !platform.pauseGate!.isCompleted) {
      platform.pauseGate!.complete(
        const WakeWordOperationResult(
          success: true,
          status: WakeWordStatus.paused,
          audioReleased: true,
        ),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
    lock.dispose();
    wake.dispose();
    router.dispose();
    await platform.controller.close();
  });
  expect((await wake.setOptIn(true)).success, isTrue);
  return _Environment(platform, wake, voice, lock, router);
}

void main() {
  testWidgets(
    'Home wake opens Voice and waits for native microphone acknowledgement',
    (tester) async {
      final env = await _open(tester);
      env.platform.pauseGate = Completer<WakeWordOperationResult>();
      final event = env.platform.detection(DateTime.now());
      env.platform.emit(event);
      await _frames(tester);
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(env.platform.pauses, 1);
      expect(env.voice.starts, 0);
      env.platform.pauseGate!.complete(
        WakeWordOperationResult(
          success: true,
          status: WakeWordStatus.paused,
          audioReleased: true,
          generation: ++env.platform.generation,
        ),
      );
      await _frames(tester);
      expect(env.voice.starts, 1);
      expect(env.voice.requestedOnDevice, isTrue);
      env.platform.emit(event);
      await _frames(tester);
      expect(env.voice.starts, 1);
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'idle reduced-motion Voice schedules a frame and consumes wake without another page',
    (tester) async {
      final env = await _open(tester, initial: '/voice');
      final before =
          env.router.routerDelegate.currentConfiguration.matches.length;
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      env.platform.emit(env.platform.detection(DateTime.now()));
      await tester.idle();
      expect(
        tester.binding.hasScheduledFrame,
        isTrue,
        reason:
            'Wake must request its own frame when there is no ticker or touch',
      );
      expect(env.voice.starts, 0);
      await _frames(tester);
      expect(env.voice.starts, 1);
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(
        env.router.routerDelegate.currentConfiguration.matches.length,
        before,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('owner lock during delayed handoff prevents speech capture', (
    tester,
  ) async {
    final env = await _open(tester);
    env.platform.pauseGate = Completer<WakeWordOperationResult>();
    env.platform.emit(env.platform.detection(DateTime.now()));
    await _frames(tester);
    expect(env.platform.pauses, 1);
    env.platform.pauseGate!.complete(
      WakeWordOperationResult(
        success: true,
        status: WakeWordStatus.paused,
        audioReleased: true,
        generation: ++env.platform.generation,
      ),
    );
    // Revoke the owner after the native acknowledgement resolves, before the
    // asynchronous speech-start continuation gets its turn.
    await env.lock.lock();
    await _frames(tester);
    expect(env.voice.starts, 0);
    expect(env.wake.optedIn, isTrue);
    expect(env.wake.activationAllowed, isFalse);
    expect(env.wake.hasAudioOwner, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'background clears a queued activation and stops the wake microphone',
    (tester) async {
      final env = await _open(tester);
      env.platform.emit(env.platform.detection(DateTime.now()));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await _frames(tester);
      expect(env.voice.starts, 0);
      expect(env.platform.stops, greaterThanOrEqualTo(1));
      expect(env.wake.optedIn, isTrue);
      expect(env.wake.activationAllowed, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _frames(tester);
      expect(
        env.voice.starts,
        0,
        reason: 'Old detections must not replay on resume',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'closing an active Voice capture resumes wake for the Home screen',
    (tester) async {
      final env = await _open(tester);
      env.platform.emit(env.platform.detection(DateTime.now()));
      await _frames(tester);
      expect(env.voice.starts, 1);
      env.router.pop();
      await _frames(tester);
      expect(find.byType(VoiceScreen), findsNothing);
      expect(env.wake.hasAudioOwner, isFalse);
      expect(env.platform.resumes, 1);
      env.platform.emit(env.platform.detection(DateTime.now()));
      await _frames(tester);
      expect(find.byType(VoiceScreen), findsOneWidget);
      expect(env.voice.starts, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
