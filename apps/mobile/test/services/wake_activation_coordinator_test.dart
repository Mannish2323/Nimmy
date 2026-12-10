import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/voice/wake_activation_coordinator.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

import '../helpers/fake_wake_word_platform.dart';

WakeActivationContext scope({
  bool foreground = true,
  bool unlocked = true,
  bool active = true,
  bool idle = true,
  bool device = true,
  int session = 1,
}) => WakeActivationContext(
  foreground: foreground,
  ownerUnlocked: unlocked,
  sessionActive: active,
  sessionGeneration: session,
  idle: idle,
  deviceVoiceAvailable: device,
);

Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late FakeWakeWordPlatform platform;
  late WakeWordService wake;
  late WakeActivationCoordinator coordinator;
  late DateTime now;
  late int navigations;
  setUp(() async {
    now = DateTime.utc(2026, 12, 10, 12);
    navigations = 0;
    platform = FakeWakeWordPlatform();
    wake = WakeWordService(platform: platform, now: () => now);
    await wake.initialize();
    coordinator = WakeActivationCoordinator(
      wake: wake,
      now: () => now,
      openVoice: () => navigations++,
    );
    coordinator.updateContext(scope());
    await flush();
  });
  tearDown(() async {
    coordinator.dispose();
    await flush();
    wake.dispose();
    await platform.controller.close();
  });

  test(
    'fresh Home detection queues one token and opens device Voice',
    () async {
      await wake.setOptIn(true);
      platform.emit(platform.detection(now));
      await flush();
      expect(navigations, 1);
      final token = coordinator.consumeActivation(
        canCapture: true,
        surfaceIsCurrent: true,
      );
      expect(token, isNotNull);
      expect(
        coordinator.consumeActivation(canCapture: true, surfaceIsCurrent: true),
        isNull,
      );
      expect(coordinator.isActivationCurrent(token!), isTrue);
      coordinator.completeActivation(token);
      await flush();
      expect(
        platform.resumes,
        1,
        reason: 'Unconsumed microphone must not leave wake stuck',
      );
    },
  );

  test(
    'duplicate and concurrent detections never replace a pending token',
    () async {
      await wake.setOptIn(true);
      final event = platform.detection(now);
      platform.emit(event);
      platform.emit(event);
      platform.emit(platform.detection(now, sequence: 2));
      await flush();
      expect(navigations, 1);
      expect(coordinator.pending?.event.eventId, event.eventId);
      expect(platform.resumes, 0);
    },
  );

  test(
    'stale, future, nonlocal and missing timestamp events are rejected',
    () async {
      await wake.setOptIn(true);
      for (final event in [
        platform.detection(now.subtract(const Duration(seconds: 5))),
        platform.detection(now.add(const Duration(seconds: 2)), sequence: 2),
        platform.detection(now, sequence: 3, local: false),
        WakeWordEvent.fromMap({
          'type': 'wake_detected',
          'status': 'wake_detected',
          'local': true,
          'eventId': '${platform.generation}:4',
          'generation': platform.generation,
        }),
      ]) {
        platform.emit(event);
        await flush();
      }
      expect(navigations, 0);
      expect(coordinator.pending, isNull);
      expect(platform.resumes, greaterThanOrEqualTo(1));
      expect(WakeWordEvent.fromMap({}).timestamp.millisecondsSinceEpoch, 0);
    },
  );

  test(
    'locked/background clears pending, retains consent and revokes old run',
    () async {
      await wake.setOptIn(true);
      final old = platform.detection(now);
      platform.emit(old);
      await flush();
      coordinator.updateContext(scope(foreground: false, unlocked: false));
      await flush();
      expect(coordinator.pending, isNull);
      expect(wake.optedIn, isTrue);
      expect(wake.suspended, isTrue);
      expect(platform.stops, 1);
      platform.emit(old);
      await flush();
      expect(navigations, 1);
      coordinator.updateContext(scope());
      await flush();
      expect(
        platform.starts,
        2,
        reason: 'Only the explicitly started run may return',
      );
      platform.emit(old);
      await flush();
      expect(navigations, 1);
    },
  );

  test(
    'restored consent never starts recording after foreground/unlock',
    () async {
      wake.restoreOptIn(true);
      coordinator.updateContext(scope(foreground: false));
      coordinator.updateContext(scope());
      await flush();
      expect(platform.starts, 0);
      expect(wake.explicitlyStarted, isFalse);
      expect((await wake.enable()).success, isTrue);
      expect(platform.starts, 1);
    },
  );

  test(
    'busy owner ignores detection and safely resumes the wake engine',
    () async {
      await wake.setOptIn(true);
      coordinator.updateContext(scope(idle: false));
      platform.emit(platform.detection(now));
      await flush();
      expect(navigations, 0);
      expect(platform.resumes, 1);
    },
  );

  test(
    'ended owner session and cloud transport cannot activate Voice',
    () async {
      await wake.setOptIn(true);
      coordinator.updateContext(scope(active: false));
      await flush();
      platform.emit(platform.detection(now));
      await flush();
      coordinator.updateContext(scope(device: false));
      await flush();
      platform.emit(platform.detection(now, sequence: 2));
      await flush();
      expect(navigations, 0);
      expect(wake.activationAllowed, isFalse);
    },
  );

  test('session change or expiry cannot consume a queued activation', () async {
    await wake.setOptIn(true);
    platform.emit(platform.detection(now));
    await flush();
    coordinator.updateContext(scope(session: 2));
    expect(coordinator.pending, isNull);
    platform.emit(platform.detection(now, sequence: 2));
    await flush();
    now = now.add(const Duration(seconds: 5));
    expect(
      coordinator.consumeActivation(canCapture: true, surfaceIsCurrent: true),
      isNull,
    );
    expect(coordinator.pending, isNull);
  });

  test('hidden Voice cannot steal a token from the current surface', () async {
    await wake.setOptIn(true);
    platform.emit(platform.detection(now));
    await flush();
    expect(
      coordinator.consumeActivation(canCapture: true, surfaceIsCurrent: false),
      isNull,
    );
    expect(coordinator.pending, isNotNull);
    expect(
      coordinator.consumeActivation(canCapture: true, surfaceIsCurrent: true),
      isNotNull,
    );
  });

  test(
    'handoff waits for native release and never grants a second microphone',
    () async {
      await wake.setOptIn(true);
      platform.emit(platform.detection(now));
      await flush();
      final token = coordinator.consumeActivation(
        canCapture: true,
        surfaceIsCurrent: true,
      )!;
      platform.pauseGate = Completer<WakeWordOperationResult>();
      final owner = Object();
      var ready = false;
      final acquired = wake.acquireAudio(owner).then((value) {
        ready = value;
        return value;
      });
      await flush();
      expect(ready, isFalse);
      expect(await wake.acquireAudio(Object()), isFalse);
      platform.pauseGate!.complete(
        WakeWordOperationResult(
          success: true,
          status: WakeWordStatus.paused,
          audioReleased: true,
          generation: ++platform.generation,
        ),
      );
      expect(await acquired, isTrue);
      expect(
        coordinator.isActivationCurrent(token),
        isTrue,
        reason: 'Native generation advances during the legitimate handoff',
      );
      coordinator.completeActivation(token);
      await flush();
      expect(platform.resumes, 0);
      await wake.releaseAudio(owner);
      expect(platform.resumes, 1);
    },
  );

  test(
    'model preflight permits unverified assets and uses metadata threshold',
    () async {
      expect(wake.capabilities.modelValidated, isFalse);
      expect(wake.canEnable, isTrue);
      wake.restoreOptIn(true);
      expect((await wake.enable(threshold: .01)).success, isTrue);
      expect(platform.thresholdReceived, .73);
    },
  );

  test(
    'invalid model blocks native start and keeps the manual fallback',
    () async {
      platform.modelStatus = 'invalid';
      await wake.refreshCapabilities();
      expect(wake.canEnable, isFalse);
      expect((await wake.setOptIn(true)).success, isFalse);
      expect(platform.starts, 0);
      expect(wake.optedIn, isFalse);
      final owner = Object();
      expect(await wake.acquireAudio(owner), isTrue);
      await wake.releaseAudio(owner);
    },
  );

  test(
    'notification Turn off revokes pending/in-flight run and never auto-restarts',
    () async {
      await wake.setOptIn(true);
      platform.emit(platform.detection(now));
      await flush();
      final token = coordinator.consumeActivation(
        canCapture: true,
        surfaceIsCurrent: true,
      )!;
      platform.emit(
        WakeWordEvent(
          type: 'status',
          status: WakeWordStatus.paused,
          timestamp: now,
          local: true,
          reason: 'notification_stopped',
          generation: ++platform.generation,
          audioReleased: false,
        ),
      );
      await flush();
      expect(coordinator.isActivationCurrent(token), isFalse);
      expect(coordinator.pending, isNull);
      expect(wake.explicitlyStarted, isFalse);
      expect(wake.optedIn, isTrue);
      final owner = Object();
      expect(await wake.acquireAudio(owner), isTrue);
      await wake.releaseAudio(owner);
      coordinator.updateContext(scope(foreground: false));
      coordinator.updateContext(scope());
      await flush();
      expect(platform.starts, 1);
      expect(platform.resumes, 0);
    },
  );

  test(
    'foreground return waits for the previous native stop acknowledgement',
    () async {
      await wake.setOptIn(true);
      platform.stopGate = Completer<WakeWordOperationResult>();
      coordinator.updateContext(scope(foreground: false));
      await flush();
      coordinator.updateContext(scope());
      await flush();
      expect(platform.stops, 1);
      expect(platform.starts, 1);
      platform.stopGate!.complete(
        WakeWordOperationResult(
          success: true,
          status: WakeWordStatus.stopped,
          audioReleased: true,
          generation: ++platform.generation,
        ),
      );
      platform.stopGate = null;
      await flush();
      expect(platform.starts, 2);
    },
  );

  test(
    'foreground return resumes after an old Voice surface releases its lease',
    () async {
      await wake.setOptIn(true);
      final owner = Object();
      expect(await wake.acquireAudio(owner), isTrue);
      coordinator.updateContext(scope(foreground: false));
      await flush();
      coordinator.updateContext(scope());
      await flush();
      expect(
        platform.starts,
        1,
        reason: 'Old capture still owns the microphone',
      );
      await wake.releaseAudio(owner, resumeWake: false);
      await flush();
      expect(platform.starts, 2);
    },
  );
}
