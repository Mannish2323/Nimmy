import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

import '../helpers/fake_wake_word_platform.dart';

class _Permissions extends Fake implements PermissionService {
  _Permissions(this.approve);
  final Future<NimmyPermissionStatus> Function(NimmyPermission) approve;
  @override
  Future<NimmyPermissionStatus> request(NimmyPermission permission) =>
      approve(permission);
}

class _HandsFree extends FakeWakeWordPlatform implements HandsFreePlatform {
  String? requestedLocale;
  @override
  Future<WakeWordOperationResult> startHandsFree({required String locale}) {
    requestedLocale = locale;
    return start();
  }

  @override
  Future<WakeWordOperationResult> continueHandsFree() => resume();
}

void main() {
  late _HandsFree platform;
  late WakeWordService service;

  setUp(() async {
    platform = _HandsFree();
    service = WakeWordService(platform: platform);
    await service.initialize();
  });
  tearDown(() async {
    service.dispose();
    await platform.controller.close();
  });

  test(
    'permission prompts may pause the visible owner without losing consent',
    () async {
      await service.updateActivationScope(allowed: true);
      var prompts = 0;
      await service.requestHandsFree(
        _Permissions((p) async {
          prompts++;
          await service.updateActivationScope(allowed: false);
          await service.updateActivationScope(allowed: true);
          return NimmyPermissionStatus.allowed;
        }),
        'hi-IN',
      );
      expect(prompts, 2);
      expect(service.handsFree, isTrue);
      expect(platform.starts, 1);
    },
  );
  test(
    'denied notification permission and account closure cannot start a run',
    () async {
      await service.updateActivationScope(allowed: true);
      await service.requestHandsFree(
        _Permissions(
          (p) async => p == NimmyPermission.microphone
              ? NimmyPermissionStatus.allowed
              : NimmyPermissionStatus.denied,
        ),
        'hi-IN',
      );
      expect(service.handsFree, isFalse);
      expect(service.setupError, isNotNull);
      await service.requestHandsFree(
        _Permissions((p) async {
          await service.disable();
          return NimmyPermissionStatus.allowed;
        }),
        'en-IN',
      );
      expect(platform.starts, 0);
    },
  );
  test('saved opt-in never grants background authority', () async {
    service.restoreOptIn(true);
    expect((await service.enableHandsFree(locale: 'hi-IN')).success, isFalse);
    await service.updateActivationScope(allowed: true);
    expect(platform.starts, 0);
    expect((await service.enable()).success, isTrue);
    expect(platform.requestedLocale, isNull);
    await service.updateActivationScope(allowed: false);
    expect(platform.stops, 1);
    expect(service.handsFree, isFalse);
  });

  test(
    'explicit continuation never replays a locked event on unlock',
    () async {
      await service.updateActivationScope(allowed: true);
      expect((await service.enableHandsFree(locale: 'en-IN')).success, isTrue);
      expect(platform.requestedLocale, 'en-IN');
      final received = <WakeWordEvent>[];
      service.detections.listen(received.add);
      await service.updateActivationScope(allowed: false);
      expect(platform.stops, 0);
      expect(service.runStartedAt, isNull);
      platform.emit(platform.detection(DateTime.now()));
      await Future<void>.delayed(Duration.zero);
      expect(received, isEmpty);
      await service.updateActivationScope(allowed: true);
      expect(received, isEmpty);
      expect(service.runStartedAt, isNotNull);
      expect(platform.starts, 1);
      platform.emit(platform.detection(DateTime.now(), sequence: 2));
      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      await service.disable();
      expect(service.handsFree, isFalse);
      expect(platform.stops, 1);
    },
  );

  test(
    'released app recorder rearms a live grant in background only after release',
    () async {
      await service.updateActivationScope(allowed: true);
      await service.enableHandsFree(locale: 'hi-IN');
      final owner = Object();
      expect(await service.acquireAudio(owner), isTrue);
      await service.updateActivationScope(allowed: false);
      expect(platform.resumes, 0);
      await service.releaseAudio(Object());
      expect(platform.resumes, 0);
      await service.releaseAudio(owner, resumeWake: false);
      expect(platform.resumes, 1);
      expect(platform.starts, 1);
      expect(platform.stops, 0);
      expect(service.activationAllowed, isFalse);
    },
  );

  test('native turn survives unlock, notification stop revokes it', () async {
    await service.updateActivationScope(allowed: true);
    await service.enableHandsFree(locale: 'hi-IN');
    await service.updateActivationScope(allowed: false);
    void emit(String reason) => platform.emit(
      WakeWordEvent(
        type: 'status',
        status: WakeWordStatus.paused,
        reason: reason,
        timestamp: DateTime.now(),
        generation: platform.generation,
        local: true,
      ),
    );
    emit('hands_free_turn');
    await Future<void>.delayed(Duration.zero);
    await service.updateActivationScope(allowed: true);
    expect(service.publicTurn, isTrue);
    expect(platform.resumes, 0);
    emit('notification_stopped');
    await Future<void>.delayed(Duration.zero);
    expect(service.handsFree, isFalse);
    await service.updateActivationScope(allowed: false);
    await service.updateActivationScope(allowed: true);
    expect(platform.resumes, 0);
    expect(platform.starts, 1);
  });
}
