import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/network/api_client.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/models/audit_event.dart';
import 'package:nimmy/models/calendar_event.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/task.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

final _now = DateTime.utc(2026, 12, 10, 10);
final _later = DateTime.utc(2026, 12, 11, 10).toIso8601String();

class _Api extends NimmyApiClient {
  _Api() : super(baseUrl: 'https://test.invalid');
  late Future<AiChatResponse> Function() reply;
  bool receiptAcknowledged = true;
  final receipts = <Map<String, String?>>[];
  @override
  Future<AiChatResponse> sendChatConversation(
    List<Map<String, dynamic>> messages, {
    String? accessToken,
    String? deviceId,
    String sessionId = 'mobile-session',
    String timezone = 'Asia/Kolkata',
    String source = 'text',
    Map<String, dynamic>? context,
  }) => reply();
  @override
  Future<bool> recordLocalToolReceipt({
    required String requestId,
    required String toolName,
    String? localRecordId,
    bool wasDuplicate = false,
    String? warning,
    String source = 'text',
    String? accessToken,
    String? deviceId,
  }) async {
    receipts.add({
      'request': requestId,
      'tool': toolName,
      'record': localRecordId,
      'token': accessToken,
    });
    return receiptAcknowledged;
  }

  @override
  Future<void> syncToolCancellation({
    required String requestId,
    required String toolName,
    String source = 'text',
    String? reason,
    String? accessToken,
    String? deviceId,
  }) async {}
}

class _DelayedRepository extends InMemoryNimmyRepository {
  Completer<void>? confirmationGate;
  Completer<void>? mutationGate;
  final confirmationEntered = Completer<void>();
  final mutationEntered = Completer<void>();
  @override
  Future<void> appendAuditEvent(AuditEvent event) async {
    if (event.status == AuditStatus.confirmed && confirmationGate != null) {
      if (!confirmationEntered.isCompleted) confirmationEntered.complete();
      await confirmationGate!.future;
    }
    await super.appendAuditEvent(event);
  }

  @override
  Future<void> saveTask(NimmyTask task) async {
    if (mutationGate != null) {
      if (!mutationEntered.isCompleted) mutationEntered.complete();
      await mutationGate!.future;
    }
    await super.saveTask(task);
  }
}

class _Scheduler implements ReminderScheduler {
  final scheduled = <NimmyReminder>[];
  final cancelled = <String>[];
  bool failCancellation = false;
  @override
  String get timezone => 'Asia/Kolkata';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> schedule(NimmyReminder reminder) async {
    scheduled.add(reminder);
    return false;
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
    if (failCancellation) throw StateError('Alarm remains active');
  }
}

AiChatResponse _response(
  String tool,
  Map<String, dynamic> args, {
  String request = 'request-1',
  DateTime? expiry,
}) => AiChatResponse(
  reply: 'Review this action.',
  intent: 'action',
  requiresConfirmation: false,
  sessionId: 's',
  toolProposals: [
    AiToolProposalPayload(
      requestId: request,
      toolName: tool,
      intent: 'action',
      arguments: args,
      requiresConfirmation: false,
      summary: 'Review',
      expiresAt: expiry,
    ),
  ],
);
NimmyTask _task(String id, String title) => NimmyTask(
  id: id,
  userId: 'local-user',
  title: title,
  createdAt: _now,
  updatedAt: _now,
);
void main() {
  late _DelayedRepository repository;
  late _Api api;
  late _Scheduler scheduler;
  late ToolRegistry registry;
  late NimmyController controller;
  late DateTime clockNow;
  late String token;
  setUp(() async {
    repository = _DelayedRepository();
    await repository.initialize();
    await repository.saveTask(_task('task-1', 'Buy groceries'));
    await repository.saveReminder(
      NimmyReminder(
        id: 'reminder-1',
        userId: 'local-user',
        requestId: 'old',
        title: 'Water',
        scheduledAt: DateTime.parse(_later),
        timezone: 'Asia/Kolkata',
        source: InteractionSource.text,
        status: ReminderStatus.pending,
        createdAt: _now,
        updatedAt: _now,
        notificationScheduled: true,
      ),
    );
    await repository.saveCalendarEvent(
      NimmyCalendarEvent(
        id: 'event-1',
        userId: 'local-user',
        title: 'Meeting',
        startTime: DateTime.parse(_later),
        createdAt: _now,
        updatedAt: _now,
      ),
    );
    clockNow = _now;
    token = 'owner-a';
    api = _Api();
    scheduler = _Scheduler();
    api.reply = () async => _response('create_task', {'title': 'Study'});
    registry = ToolRegistry(
      repository: repository,
      reminderScheduler: scheduler,
      clock: () => clockNow,
    );
    controller = NimmyController(
      repository: repository,
      intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
      toolRegistry: registry,
      apiClient: api,
      accessTokenProvider: () => token,
      clock: () => clockNow,
    );
    await controller.initialize();
  });
  tearDown(() => controller.dispose());
  final mappings = <String, Map<String, dynamic>>{
    'create_reminder': {
      'title': 'Study',
      'scheduled_at': _later,
      'timezone': 'Asia/Kolkata',
      'notes': 'Chapter 1',
    },
    'reschedule_reminder': {
      'id': 'reminder-1',
      'scheduled_at': _later,
      'reason': 'Later',
    },
    'delete_reminder': {'id': 'reminder-1'},
    'save_memory': {
      'content': 'Prefer concise replies',
      'category': 'preference',
      'importance': 'high',
      'source_reference': 'explicit user',
    },
    'create_task': {
      'title': 'Study',
      'priority': 'high',
      'due_date': _later,
      'timezone': 'Asia/Kolkata',
      'description': 'Read chapter',
      'tags': ['exam'],
    },
    'edit_task': {
      'task_id': 'task-1',
      'title': 'Buy fruit',
      'priority': 'low',
      'due_date': _later,
      'description': 'Apples',
      'tags': ['home'],
    },
    'complete_task': {'task_id': 'task-1', 'completed_at': _later},
    'delete_task': {'task_id': 'task-1'},
    'reschedule_task': {
      'task_id': 'task-1',
      'new_due_date': _later,
      'reason': 'Later',
    },
    'create_calendar_event': {
      'title': 'Call',
      'start_time': _later,
      'end_time': DateTime.utc(2026, 12, 11, 11).toIso8601String(),
      'is_all_day': false,
      'event_type': 'meeting',
      'description': 'Review',
      'location': 'Home',
      'color_hex': '#ffffff',
      'task_id': 'task-1',
    },
    'edit_calendar_event': {
      'id': 'event-1',
      'title': 'New title',
      'start_time': _later,
      'is_all_day': true,
      'event_type': 'personal',
      'description': 'Updated',
      'location': 'Office',
      'color_hex': '#000000',
    },
    'delete_calendar_event': {'id': 'event-1'},
    'reschedule_calendar_event': {
      'id': 'event-1',
      'start_time': _later,
      'reason': 'Later',
    },
    'create_note': {'title': 'Note', 'content': 'Bring the notebook'},
    'launch_app': {
      'app_name': 'YouTube',
      'package_name': 'com.google.android.youtube',
    },
  };
  for (final entry in mappings.entries) {
    test(
      '${entry.key} maps all supplied fields and still requires confirmation',
      () async {
        api.reply = () async => _response(entry.key, entry.value);
        await controller.submitCommand('Propose an action');
        final proposal = controller.pendingProposal;
        expect(proposal, isNotNull);
        expect(proposal!.toolName, entry.key);
        expect(registry.requiresConfirmation(proposal), isTrue);
        final actual = proposal.input.toJson();
        for (final field in entry.value.entries) {
          expect(actual[field.key], field.value, reason: field.key);
        }
        expect(api.receipts, isEmpty);
        expect(
          (await repository.listAuditEvents()).where(
            (e) => e.status == AuditStatus.executed,
          ),
          isEmpty,
        );
      },
    );
  }
  test(
    'confirmation executes one local record and one audit-only receipt',
    () async {
      await controller.submitCommand('Create study task');
      final proposal = controller.pendingProposal;
      final result = await controller.confirmPending(
        expectedProposal: proposal,
      );
      expect(result?.success, isTrue);
      expect((await repository.listTasks()).length, 2);
      expect(api.receipts.single['record'], result!.recordId);
      expect(api.receipts.single['token'], 'owner-a');
      expect(
        await controller.confirmPending(expectedProposal: proposal),
        isNull,
      );
      expect(api.receipts.length, 1);
    },
  );
  test(
    'receipt failure preserves completed local action with warning',
    () async {
      api.receiptAcknowledged = false;
      await controller.submitCommand('Create study task');
      final result = await controller.confirmPending();
      expect(result?.success, isTrue);
      expect(result?.warning, contains('receipt was not acknowledged'));
      expect((await repository.listTasks()).length, 2);
    },
  );
  for (final args in <Map<String, dynamic>>[
    {},
    {'title_query': ''},
    {'task_id': 'foreign-owner-task'},
  ]) {
    test('unsafe task selector is rejected: $args', () async {
      api.reply = () async => _response('delete_task', args);
      final result = await controller.submitCommand('Delete task');
      expect(result.clarification, isNotEmpty);
      expect(controller.pendingProposal, isNull);
      expect((await repository.listTasks()).length, 1);
    });
  }
  test('duplicate exact and partial titles are ambiguous', () async {
    await repository.saveTask(_task('task-2', 'Buy groceries'));
    await controller.refresh();
    for (final query in ['Buy groceries', 'groceries']) {
      api.reply = () async => _response('delete_task', {'title_query': query});
      await controller.submitCommand('Delete task');
      expect(controller.pendingProposal, isNull);
      expect(controller.assistantMessage, contains('More than one'));
    }
  });
  test(
    'a unique nonempty title selector resolves the exact local task',
    () async {
      api.reply = () async =>
          _response('delete_task', {'title_query': 'groceries'});
      await controller.submitCommand('Delete groceries task');
      expect(controller.pendingProposal?.input.toJson()['task_id'], 'task-1');
    },
  );
  test('unknown model fields never silently become executable', () async {
    api.reply = () async =>
        _response('create_task', {'title': 'Study', 'send_to': 'other person'});
    await controller.submitCommand('Make a task');
    expect(controller.pendingProposal, isNull);
    expect(controller.assistantMessage, contains('unsupported'));
  });
  test(
    'late response after owner switch cannot repopulate private state',
    () async {
      final pending = Completer<AiChatResponse>();
      api.reply = () => pending.future;
      final request = controller.submitCommand('Create private task');
      controller.invalidateOwnerSession();
      token = 'owner-b';
      pending.complete(_response('create_task', {'title': 'Late task'}));
      await request;
      expect(controller.sessionActive, isFalse);
      expect(controller.pendingProposal, isNull);
      expect(controller.tasks, isEmpty);
      expect(controller.conversationHistory, isEmpty);
      expect(api.receipts, isEmpty);
    },
  );
  test('cancelled request cannot overwrite a newer proposal', () async {
    final pending = Completer<AiChatResponse>();
    api.reply = () => pending.future;
    final old = controller.submitCommand('Old request');
    controller.cancelActiveInteraction();
    api.reply = () async =>
        _response('create_task', {'title': 'New task'}, request: 'new');
    await controller.submitCommand('New request');
    final newProposal = controller.pendingProposal;
    pending.complete(_response('create_task', {'title': 'Old task'}));
    await old;
    expect(identical(controller.pendingProposal, newProposal), isTrue);
    expect(newProposal?.requestId, 'new');
  });
  test('stale cancellation token cannot revoke a newer interaction', () async {
    await controller.submitCommand('First');
    final generation = controller.interactionGeneration;
    controller.cancelActiveInteraction();
    await controller.submitCommand('Second');
    final proposal = controller.pendingProposal;
    await controller.cancelPending(
      expectedGeneration: generation,
      notify: false,
    );
    expect(identical(controller.pendingProposal, proposal), isTrue);
  });
  test('owner switch during confirmation audit prevents mutation', () async {
    await controller.submitCommand('Create study task');
    repository.confirmationGate = Completer<void>();
    final confirming = controller.confirmPending();
    await repository.confirmationEntered.future;
    controller.invalidateOwnerSession();
    repository.confirmationGate!.complete();
    expect(await confirming, isNull);
    expect((await repository.listTasks()).length, 1);
    expect(api.receipts, isEmpty);
  });
  test(
    'entered local commit may finish but cannot send a new-owner receipt',
    () async {
      await controller.submitCommand('Create study task');
      repository.mutationGate = Completer<void>();
      final confirming = controller.confirmPending();
      await repository.mutationEntered.future;
      controller.invalidateOwnerSession();
      token = 'owner-b';
      repository.mutationGate!.complete();
      expect(await confirming, isNull);
      expect((await repository.listTasks()).length, 2);
      expect(controller.tasks, isEmpty);
      expect(api.receipts, isEmpty);
    },
  );
  test(
    'old controller direct callbacks cannot mutate after invalidation',
    () async {
      final reminder = controller.reminders.single;
      final task = controller.tasks.single;
      final event = controller.calendarEvents.single;
      controller.invalidateOwnerSession();
      await controller.createTask(title: 'Late');
      await controller.deleteTask(task.id);
      await controller.toggleTaskCompletion(task);
      await controller.createProject(title: 'Late');
      await controller.createGoal(title: 'Late');
      await controller.createHabit(title: 'Late');
      await controller.deleteReminder(reminder);
      await controller.rescheduleReminder(
        reminder,
        _now.add(const Duration(days: 2)),
      );
      await controller.createCalendarEvent(title: 'Late', startTime: _now);
      await controller.deleteCalendarEvent(event.id);
      expect((await repository.listTasks()).single.title, 'Buy groceries');
      expect(await repository.listProjects(), isEmpty);
      expect(await repository.listGoals(), isEmpty);
      expect(await repository.listHabits(), isEmpty);
      expect((await repository.listReminders()).length, 1);
      expect((await repository.listCalendarEvents()).length, 1);
      expect(await repository.listAuditEvents(), isEmpty);
      expect(scheduler.cancelled, isEmpty);
    },
  );
  test('expired proposal cannot execute from an old review', () async {
    await controller.submitCommand('Create study task');
    clockNow = _now.add(const Duration(minutes: 3));
    expect(await controller.confirmPending(), isNull);
    expect(controller.pendingProposal, isNull);
    expect((await repository.listTasks()).length, 1);
    expect(api.receipts, isEmpty);
  });
  test(
    'direct reminder reschedule uses scheduler and preserves failed scheduling warning',
    () async {
      final reminder = controller.reminders.single;
      final later = _now.add(const Duration(days: 2));
      final result = await controller.rescheduleReminder(
        reminder,
        later,
        reason: 'Later',
      );
      expect(result?.success, isTrue);
      expect(result?.warning, isNotEmpty);
      expect(scheduler.cancelled, [reminder.id]);
      expect(scheduler.scheduled.single.scheduledAt, later);
      expect(
        (await repository.listReminders()).single.notificationScheduled,
        isFalse,
      );
      expect(controller.warning, result?.warning);
    },
  );
  test(
    'direct reminder delete preserves record when alarm cancellation fails',
    () async {
      scheduler.failCancellation = true;
      final result = await controller.deleteReminder(
        controller.reminders.single,
      );
      expect(result?.success, isFalse);
      expect((await repository.listReminders()).length, 1);
      expect(controller.assistantMessage, result?.message);
    },
  );
}
