import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

class _FakeWakeWordPlatform implements WakeWordPlatform {
  final eventsController = StreamController<WakeWordEvent>.broadcast();
  int starts = 0;
  int stops = 0;
  int pauses = 0;
  int resumes = 0;
  bool acknowledgePause = true;
  Completer<WakeWordOperationResult>? pauseGate;
  @override
  Stream<WakeWordEvent> get events => eventsController.stream;
  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities(
        supported: true,
        local: true,
        serviceRunning: false,
        status: WakeWordStatus.stopped,
        microphonePermission: true,
        notificationPermission: true,
        modelInstalled: true,
        featureModelsInstalled: true,
        missingAssets: [],
        phrases: ['Hey Nimmy', 'Nimmy'],
        requiresVisibleNotification: true,
        canAutoStartAfterBoot: false,
      );
  @override
  Future<WakeWordOperationResult> start({double threshold = .5}) async {
    starts++;
    return const WakeWordOperationResult(
      success: true,
      status: WakeWordStatus.active,
    );
  }

  @override
  Future<WakeWordOperationResult> stop() async {
    stops++;
    return const WakeWordOperationResult(
      success: true,
      status: WakeWordStatus.stopped,
      audioReleased: true,
    );
  }

  @override
  Future<WakeWordOperationResult> pause({required String reason}) async {
    pauses++;
    return pauseGate == null
        ? WakeWordOperationResult(
            success: true,
            status: WakeWordStatus.paused,
            audioReleased: acknowledgePause,
          )
        : pauseGate!.future;
  }

  @override
  Future<WakeWordOperationResult> resume() async {
    resumes++;
    return const WakeWordOperationResult(
      success: true,
      status: WakeWordStatus.active,
    );
  }
}

WakeWordEvent _detection() => WakeWordEvent(
  type: 'wake_detected',
  status: WakeWordStatus.wakeDetected,
  timestamp: DateTime.utc(2026, 12, 10),
  local: true,
  phrase: 'Hey Nimmy',
  score: .91,
);
void main() {
  late _FakeWakeWordPlatform platform;
  late WakeWordService service;
  setUp(() async {
    platform = _FakeWakeWordPlatform();
    service = WakeWordService(platform: platform);
    await service.initialize();
    await service.updateActivationScope(allowed: true);
  });
  tearDown(() async {
    service.dispose();
    await platform.eventsController.close();
  });
  test('forwards local detections only after explicit opt-in', () async {
    final detections = <WakeWordEvent>[];
    final subscription = service.detections.listen(detections.add);
    addTearDown(subscription.cancel);
    final result = await service.setOptIn(true);
    platform.eventsController.add(_detection());
    await Future<void>.delayed(Duration.zero);
    expect(result.success, isTrue);
    expect(service.status, WakeWordStatus.wakeDetected);
    expect(detections.single.phrase, 'Hey Nimmy');
  });
  test('restoring preference does not start the microphone', () async {
    expect((await service.enable()).success, isFalse);
    expect(platform.starts, 0);
    service.restoreOptIn(true);
    expect(service.optedIn, isTrue);
    expect(platform.starts, 0);
  });
  test('saved foreground auto-start waits for scope and stops on background', () async {
    await service.updateActivationScope(allowed: false);
    service.restoreOptIn(true, autoStartOnForeground: true);
    expect(platform.starts, 0);
    await service.updateActivationScope(allowed: true);
    expect(platform.starts, 1);
    expect(service.status, WakeWordStatus.active);
    await service.updateActivationScope(allowed: false);
    expect(platform.stops, 1);
    expect(service.optedIn, isTrue);
    await service.updateActivationScope(allowed: true);
    expect(platform.starts, 2);
    await service.disable();
    await service.updateActivationScope(allowed: false);
    await service.updateActivationScope(allowed: true);
    expect(platform.starts, 2);
  });
  test('audio owner waits for native release acknowledgement', () async {
    await service.setOptIn(true);
    platform.pauseGate = Completer<WakeWordOperationResult>();
    final owner = Object();
    var completed = false;
    final first = service.acquireAudio(owner).then((value) {
      completed = true;
      return value;
    });
    final repeated = service.acquireAudio(owner);
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);
    expect(await service.acquireAudio(Object()), isFalse);
    expect(platform.pauses, 1);
    platform.pauseGate!.complete(
      const WakeWordOperationResult(
        success: true,
        status: WakeWordStatus.paused,
        audioReleased: true,
      ),
    );
    expect(await first, isTrue);
    expect(await repeated, isTrue);
    await service.releaseAudio(Object());
    expect(service.audioOwnedBy(owner), isTrue);
    await service.releaseAudio(owner);
    expect(platform.resumes, 1);
    expect(service.audioOwnedBy(owner), isFalse);
  });
  test(
    'missing acknowledgement never grants competing microphone ownership',
    () async {
      await service.setOptIn(true);
      platform.acknowledgePause = false;
      expect(await service.acquireAudio(Object()), isFalse);
      expect(await service.acquireAudio(Object()), isFalse);
      expect(platform.pauses, 2);
      expect(platform.resumes, 0);
    },
  );
  test(
    'revoked opt-in stops wake and lease release cannot resume it',
    () async {
      await service.setOptIn(true);
      final owner = Object();
      expect(await service.acquireAudio(owner), isTrue);
      await service.setOptIn(false);
      await service.releaseAudio(owner);
      expect(service.optedIn, isFalse);
      expect(platform.stops, 1);
      expect(platform.resumes, 0);
    },
  );
  test(
    'detections without consent or during another lease are ignored',
    () async {
      final detections = <WakeWordEvent>[];
      final subscription = service.detections.listen(detections.add);
      addTearDown(subscription.cancel);
      platform.eventsController.add(_detection());
      await Future<void>.delayed(Duration.zero);
      await service.setOptIn(true);
      final owner = Object();
      expect(await service.acquireAudio(owner), isTrue);
      platform.eventsController.add(_detection());
      await Future<void>.delayed(Duration.zero);
      expect(detections, isEmpty);
      await service.releaseAudio(owner, resumeWake: false);
    },
  );
}
