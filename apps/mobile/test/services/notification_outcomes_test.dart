import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/audit_event.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ai.nimmy.nimmy/bridge');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DateTime now;
  late InMemoryNimmyRepository repository;
  late _Scheduler scheduler;

  setUp(() async {
    now = DateTime.now().toUtc();
    repository = InMemoryNimmyRepository();
    await repository.initialize();
    scheduler = _Scheduler();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  ToolRegistry registry({ReminderScheduler? bridge}) => ToolRegistry(
    repository: repository,
    reminderScheduler: bridge ?? scheduler,
    clock: () => now,
  );
  Future<NativeReminderScheduler> nativeScheduler({
    bool Function()? alertsEnabled,
  }) async {
    final bridge = NativeReminderScheduler(
      ownerId: 'local-user',
      repository: repository,
      alertsEnabled: alertsEnabled,
      clock: () => now,
    );
    await bridge.initialize();
    return bridge;
  }

  void mockNative({
    bool? cancelAccepted = true,
    bool scheduleAccepted = true,
    required List<MethodCall> calls,
  }) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'activateReminderOwner' => {'active': true, 'epoch': 'fixture-epoch'},
        'setReminderAlertsEnabled' => true,
        'scheduleAlarm' ||
        'restoreReminderAlarm' => {'scheduled': scheduleAccepted},
        'cancelAlarm' => cancelAccepted,
        _ => throw StateError('Unexpected native call: ${call.method}'),
      };
    });
  }

  ToolProposal create({String? recurrence}) => ToolProposal(
    requestId: 'create-review',
    intent: NimmyIntent.createReminder,
    toolName: 'create_reminder',
    source: InteractionSource.text,
    originalText: 'Review this reminder',
    input: CreateReminderInput(
      title: 'Read the plan',
      scheduledAt: now.add(const Duration(hours: 2)),
      timezone: 'UTC',
      recurrence: recurrence,
    ),
  );
  Future<NimmyReminder> seed({String? recurrence}) async {
    final value = NimmyReminder(
      id: 'existing-reminder',
      userId: 'local-user',
      requestId: 'original-request',
      title: 'Read the plan',
      scheduledAt: now.add(const Duration(hours: 1)),
      timezone: 'UTC',
      source: InteractionSource.text,
      status: ReminderStatus.pending,
      createdAt: now,
      updatedAt: now,
      notificationScheduled: true,
      recurrence: recurrence,
    );
    await repository.saveReminder(value);
    return value;
  }

  ToolProposal reschedule() => ToolProposal(
    requestId: 'reschedule-review',
    intent: NimmyIntent.rescheduleReminder,
    toolName: 'reschedule_reminder',
    source: InteractionSource.text,
    originalText: 'Review new time',
    input: RescheduleReminderInput(
      id: 'existing-reminder',
      scheduledAt: now.add(const Duration(hours: 4)),
    ),
  );
  ToolProposal delete() => const ToolProposal(
    requestId: 'delete-review',
    intent: NimmyIntent.deleteReminder,
    toolName: 'delete_reminder',
    source: InteractionSource.text,
    originalText: 'Delete reviewed reminder',
    input: DeleteReminderInput(id: 'existing-reminder'),
  );

  for (final acknowledgment in <bool?>[false, null]) {
    test('native cancellation $acknowledgment cannot report success', () async {
      final calls = <MethodCall>[];
      mockNative(cancelAccepted: acknowledgment, calls: calls);
      final bridge = await nativeScheduler();
      calls.clear();
      await expectLater(bridge.cancel('existing-reminder'), throwsStateError);
      expect(calls.map((call) => call.method), ['cancelAlarm']);
      expect(calls.single.arguments, {
        'ownerId': 'local-user',
        'epoch': 'fixture-epoch',
        'reminderId': 'existing-reminder',
      });
    });
  }

  test(
    'disabled alerts avoid the bridge and later enabling is observed',
    () async {
      var enabled = false;
      final calls = <MethodCall>[];
      mockNative(calls: calls);
      final bridge = await nativeScheduler(alertsEnabled: () => enabled);
      calls.clear();
      final reminder = await seed();
      expect(await bridge.schedule(reminder), false);
      expect(calls, isEmpty);
      enabled = true;
      expect(await bridge.schedule(reminder), true);
      expect(calls.map((call) => call.method), ['scheduleAlarm']);
    },
  );

  test(
    'false native scheduling saves without an accepted schedule claim',
    () async {
      final calls = <MethodCall>[];
      mockNative(scheduleAccepted: false, calls: calls);
      final bridge = await nativeScheduler();
      calls.clear();
      final result = await registry(bridge: bridge)
          .execute(create(), confirmed: true);
      expect(result.success, true);
      expect(result.message, 'Reminder saved.');
      expect(result.warning, contains('not confirmed'));
      final saved = (await repository.listReminders()).single;
      expect(saved.notificationScheduled, false);
      expect(calls.map((call) => call.method), ['scheduleAlarm']);
      expect(
        (await repository.listAuditEvents()).single.status,
        AuditStatus.executed,
      );
    },
  );

  test('disabled creation saves but never calls native scheduling', () async {
    final calls = <MethodCall>[];
    mockNative(calls: calls);
    final bridge = await nativeScheduler(alertsEnabled: () => false);
    calls.clear();
    final result = await registry(bridge: bridge)
        .execute(create(), confirmed: true);
    expect(result.success, true);
    expect(result.warning, isNotNull);
    expect(calls, isEmpty);
    expect(
      (await repository.listReminders()).single.notificationScheduled,
      false,
    );
  });

  test('schedule exception retains the local save with uncertainty', () async {
    scheduler.failSchedule = true;
    final result = await registry().execute(create(), confirmed: true);
    expect(result.success, true);
    expect(result.message, 'Reminder saved.');
    expect(result.warning, contains('not confirmed'));
    expect(
      (await repository.listReminders()).single.notificationScheduled,
      false,
    );
  });

  test('recurring creation warns that only one alarm is registered', () async {
    final result = await registry().execute(
      create(recurrence: 'daily'),
      confirmed: true,
    );
    expect(result.success, true);
    expect(result.warning, contains('Repeating delivery is not implemented'));
    expect(result.warning, contains('at most one alarm'));
    expect(scheduler.scheduled.length, 1);
    expect((await repository.listReminders()).single.recurrence, 'daily');
  });

  test(
    'recurring reschedule warns that only one alarm is registered',
    () async {
      await seed(recurrence: 'daily');
      final result = await registry().execute(reschedule(), confirmed: true);
      expect(result.success, true);
      expect(result.warning, contains('Repeating delivery is not implemented'));
      expect(scheduler.canceled, ['existing-reminder']);
      expect(scheduler.scheduled.length, 1);
    },
  );

  test(
    'create audit failure preserves the save and retry avoids another alarm',
    () async {
      repository = _FailAuditRepository();
      await repository.initialize();
      final tools = registry();
      final first = await tools.execute(create(), confirmed: true);
      final retry = await tools.execute(create(), confirmed: true);
      expect(first.success, true);
      expect(first.warning, contains('audit could not be saved'));
      expect(retry.success, true);
      expect(retry.wasDuplicate, true);
      expect(retry.recordId, first.recordId);
      expect(
        (await repository.listReminders()).single.notificationScheduled,
        true,
      );
      expect(scheduler.scheduled.length, 1);
    },
  );

  test(
    'reschedule audit failure preserves the actual new time and alarm',
    () async {
      repository = _FailAuditRepository();
      await repository.initialize();
      await seed();
      final result = await registry().execute(reschedule(), confirmed: true);
      expect(result.success, true);
      expect(result.warning, contains('audit could not be saved'));
      expect(result.message, contains('Android accepted'));
      final saved = (await repository.listReminders()).single;
      expect(saved.scheduledAt, now.add(const Duration(hours: 4)));
      expect(saved.notificationScheduled, true);
      expect(scheduler.scheduled.length, 1);
    },
  );

  test(
    'delete audit failure preserves actual deletion after cancellation',
    () async {
      repository = _FailAuditRepository();
      await repository.initialize();
      await seed();
      final result = await registry().execute(delete(), confirmed: true);
      expect(result.success, true);
      expect(result.warning, contains('audit could not be saved'));
      expect(await repository.listReminders(), isEmpty);
      expect(scheduler.canceled, ['existing-reminder']);
    },
  );

  test('delete cancellation failure preserves the original record', () async {
    final original = await seed();
    scheduler.failCancel = true;
    final result = await registry().execute(delete(), confirmed: true);
    expect(result.success, false);
    expect(
      (await repository.listReminders()).single.scheduledAt,
      original.scheduledAt,
    );
    expect(scheduler.scheduled, isEmpty);
    expect(
      (await repository.listAuditEvents()).single.status,
      AuditStatus.failed,
    );
  });

  test(
    'reschedule cancellation failure preserves the original record',
    () async {
      final original = await seed();
      scheduler.failCancel = true;
      final result = await registry().execute(reschedule(), confirmed: true);
      expect(result.success, false);
      final saved = (await repository.listReminders()).single;
      expect(saved.scheduledAt, original.scheduledAt);
      expect(saved.notificationScheduled, true);
      expect(scheduler.scheduled, isEmpty);
      expect(
        (await repository.listAuditEvents()).single.status,
        AuditStatus.failed,
      );
    },
  );

  test(
    'false reschedule saves the time with a warning and false status',
    () async {
      await seed();
      scheduler.acceptSchedule = false;
      final result = await registry().execute(reschedule(), confirmed: true);
      expect(result.success, true);
      expect(result.message, 'Reminder time updated.');
      expect(result.warning, isNotNull);
      final saved = (await repository.listReminders()).single;
      expect(saved.scheduledAt, now.add(const Duration(hours: 4)));
      expect(saved.notificationScheduled, false);
      expect(scheduler.canceled, ['existing-reminder']);
      expect(scheduler.scheduled.length, 1);
    },
  );
}

class _Scheduler implements ReminderScheduler {
  bool acceptSchedule = true;
  bool failSchedule = false;
  bool failCancel = false;
  final List<NimmyReminder> scheduled = [];
  final List<String> canceled = [];
  @override
  String get timezone => 'UTC';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> schedule(NimmyReminder reminder) async {
    scheduled.add(reminder);
    if (failSchedule) throw StateError('Simulated schedule failure');
    return acceptSchedule;
  }

  @override
  Future<void> cancel(String reminderId) async {
    canceled.add(reminderId);
    if (failCancel) throw StateError('Android did not confirm cancellation');
  }
}

class _FailAuditRepository extends InMemoryNimmyRepository {
  @override
  Future<void> appendAuditEvent(AuditEvent event) async {
    throw StateError('Simulated audit storage failure');
  }
}
