import 'dart:async';

import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';

class FakeWakeWordPlatform implements WakeWordPlatform {
  final controller = StreamController<WakeWordEvent>.broadcast();
  int starts = 0, stops = 0, pauses = 0, resumes = 0, generation = 0;
  String modelStatus = 'unverified';
  double recommendedThreshold = .73;
  double? thresholdReceived;
  WakeWordStatus status = WakeWordStatus.stopped;
  Completer<WakeWordOperationResult>? pauseGate;
  Completer<WakeWordOperationResult>? stopGate;
  @override
  Stream<WakeWordEvent> get events => controller.stream;
  @override
  Future<WakeWordCapabilities> capabilities() async => WakeWordCapabilities(
    supported: true,
    local: true,
    serviceRunning: status != WakeWordStatus.stopped,
    status: status,
    microphonePermission: true,
    notificationPermission: true,
    modelInstalled: true,
    featureModelsInstalled: true,
    missingAssets: const [],
    phrases: const ['Hey Nimmy', 'Nimmy'],
    requiresVisibleNotification: true,
    canAutoStartAfterBoot: false,
    modelStatus: modelStatus,
    modelValidated: modelStatus == 'validated',
    modelVersion: 'test-fixture',
    recommendedThreshold: recommendedThreshold,
    generation: generation,
  );
  @override
  Future<WakeWordOperationResult> start({double threshold = .5}) async {
    starts++;
    thresholdReceived = threshold;
    status = WakeWordStatus.active;
    return WakeWordOperationResult(
      success: true,
      status: status,
      generation: ++generation,
    );
  }

  @override
  Future<WakeWordOperationResult> stop() async {
    stops++;
    status = WakeWordStatus.stopped;
    if (stopGate != null) return stopGate!.future;
    return WakeWordOperationResult(
      success: true,
      status: status,
      audioReleased: true,
      generation: ++generation,
    );
  }

  @override
  Future<WakeWordOperationResult> pause({required String reason}) async {
    pauses++;
    if (pauseGate != null) return pauseGate!.future;
    status = WakeWordStatus.paused;
    return WakeWordOperationResult(
      success: true,
      status: status,
      audioReleased: true,
      generation: ++generation,
    );
  }

  @override
  Future<WakeWordOperationResult> resume() async {
    resumes++;
    status = WakeWordStatus.active;
    return WakeWordOperationResult(
      success: true,
      status: status,
      generation: ++generation,
    );
  }

  WakeWordEvent detection(
    DateTime timestamp, {
    int sequence = 1,
    int? eventGeneration,
    bool local = true,
  }) {
    final value = eventGeneration ?? generation;
    return WakeWordEvent(
      type: 'wake_detected',
      status: WakeWordStatus.wakeDetected,
      timestamp: timestamp,
      local: local,
      phrase: 'Nimmy',
      score: .9,
      eventId: '$value:$sequence',
      generation: value,
      audioReleased: true,
    );
  }

  void emit(WakeWordEvent event) {
    status = event.status;
    controller.add(event);
  }
}
