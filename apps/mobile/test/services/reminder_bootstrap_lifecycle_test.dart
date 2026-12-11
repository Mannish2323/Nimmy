import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/bootstrap/app_bootstrap.dart';
import 'package:nimmy/core/config/app_config.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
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

class _ReminderSession implements OwnerReminderSession {
  _ReminderSession(this.events);
  final List<String> events;
  Completer<void>? release;
  bool reject = false;
  int calls = 0;
  @override
  bool isClosed = false;

  @override
  Future<void> closeOwnerSession() async {
    calls++;
    isClosed = true;
    events.add('reminder-revoke-started');
    await release?.future;
    if (reject) throw StateError('Fixture native owner cleanup failure');
    events.add('reminder-revoked');
  }
}

class _OwnerPlatform implements OwnerUnlockPlatform {
  _OwnerPlatform(this.events);
  final List<String> events;
  @override
  Future<bool> authenticate() async => true;
  @override
  Future<void> lock() async => events.add('owner-locked');
  @override
  Future<void> openSecuritySettings() async {}
}

class _Voice extends Fake implements VoiceGateway {
  _Voice(this.events);
  final List<String> events;
  @override
  Future<bool> stopSpeaking() async {
    events.add('speech-stopped');
    return true;
  }

  @override
  Future<void> cancelListening() async => events.add('listening-cancelled');
  @override
  Future<void> shutdown() async => events.add('voice-closed');
}

class _Wake extends Fake implements WakeWordPlatform {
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

class _Companion extends CompanionSettingsController {
  _Companion() : super(store: InMemoryCompanionConfigStore());
  @override
  Future<void> stopSystemOverlay() async {}
}

Future<AppBootstrap> _bootstrap(_ReminderSession reminder) async {
  final repository = InMemoryNimmyRepository();
  await repository.initialize();
  final controller = NimmyController(
    repository: repository,
    intentParser: NimmyIntentParser(),
    toolRegistry: ToolRegistry(
      repository: repository,
      reminderScheduler: NoopReminderScheduler(),
    ),
  );
  await controller.initialize();
  final auth = AuthService(client: null);
  addTearDown(auth.dispose);
  return AppBootstrap(
    config: const AppConfig(
      supabaseUrl: '',
      supabaseAnonKey: '',
      aiBaseUrl: '',
      defaultTimezone: 'UTC',
    ),
    controller: controller,
    authService: auth,
    voiceService: _Voice(reminder.events),
    permissionService: PermissionService(),
    wakeWordService: WakeWordService(platform: _Wake()),
    companionSettings: _Companion(),
    ownerLock: OwnerLockService(platform: _OwnerPlatform(reminder.events)),
    reminderSession: reminder,
  );
}

void main() {
  test('owner transition waits for reminder revocation before lock and resource teardown', () async {
    final events = <String>[];
    final reminder = _ReminderSession(events)..release = Completer<void>();
    final bootstrap = await _bootstrap(reminder);

    final close = bootstrap.closeOwnerSession();
    expect(bootstrap.controller.sessionActive, isFalse);
    expect(events, ['reminder-revoke-started']);
    expect(bootstrap.reminderSessionClosed, isTrue);
    reminder.release!.complete();
    await close;

    expect(
      events.indexOf('reminder-revoked'),
      lessThan(events.indexOf('owner-locked')),
    );
    expect(
      events.indexOf('owner-locked'),
      lessThan(events.indexOf('voice-closed')),
    );
    expect(reminder.calls, 1);
  });

  test('failed reminder revocation still closes private resources and reports failure', () async {
    final events = <String>[];
    final reminder = _ReminderSession(events)..reject = true;
    final bootstrap = await _bootstrap(reminder);

    await expectLater(
      bootstrap.closeOwnerSession(),
      throwsA(isA<StateError>()),
    );

    expect(bootstrap.controller.sessionActive, isFalse);
    expect(events, containsAll(['owner-locked', 'voice-closed']));
    expect(events, isNot(contains('reminder-revoked')));
    expect(bootstrap.reminderSessionClosed, isTrue);
  });

  test(
    'ordinary app disposal preserves the accepted reminder owner lease',
    () async {
      final events = <String>[];
      final reminder = _ReminderSession(events);
      final bootstrap = await _bootstrap(reminder);

      await bootstrap.closeOwnerSession(revokeReminders: false);

      expect(reminder.calls, 0);
      expect(reminder.isClosed, isFalse);
      expect(events, containsAll(['owner-locked', 'voice-closed']));
      expect(bootstrap.controller.sessionActive, isFalse);
    },
  );

  test(
    'device owner locking does not revoke account reminder authority',
    () async {
      final events = <String>[];
      final reminder = _ReminderSession(events);
      final bootstrap = await _bootstrap(reminder);

      await bootstrap.ownerLock!.lock();

      expect(reminder.calls, 0);
      expect(reminder.isClosed, isFalse);
      await bootstrap.closeOwnerSession(revokeReminders: false);
    },
  );
}
