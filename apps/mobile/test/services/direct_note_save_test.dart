import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/models/audit_event.dart';
import 'package:nimmy/models/habit.dart';
import 'package:nimmy/models/memory.dart';
import 'package:nimmy/models/task.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

class _NoteRepository extends InMemoryNimmyRepository {
  bool rejectConfirmedAudit = false;
  Completer<void>? auditGate;

  @override
  Future<void> appendAuditEvent(AuditEvent event) async {
    if (event.status == AuditStatus.confirmed) {
      if (auditGate != null) await auditGate!.future;
      if (rejectConfirmedAudit) throw StateError('Fixture audit failure');
    }
    await super.appendAuditEvent(event);
  }
}

Future<NimmyController> _controller(InMemoryNimmyRepository repository) async {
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
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  test('typed note preserves punctuation, line breaks and note category', () async {
    final repository = _NoteRepository();
    final controller = await _controller(repository);
    const content =
        'Project goal: keep this wording!\nDo not interpret this as a command.';

    final result = await controller.saveNote(content);

    expect(result?.success, isTrue);
    final saved = (await repository.listMemories()).single;
    expect(saved.content, content);
    expect(saved.category, MemoryCategory.note);
    expect(controller.pendingProposal, isNull);
    expect(
      (await repository.listAuditEvents())
          .where((event) => event.status == AuditStatus.executed)
          .single
          .toolName,
      'create_note',
    );
  });

  test(
    'saving a note cannot confirm or replace an unrelated pending action',
    () async {
      final repository = _NoteRepository();
      final controller = await _controller(repository);
      await controller.submitCommand('add task unrelated action');
      final pending = controller.pendingProposal;
      expect(pending, isNotNull);

      final result = await controller.saveNote('Keep this draft.');

      expect(result?.success, isFalse);
      expect(identical(controller.pendingProposal, pending), isTrue);
      expect(await repository.listTasks(), isEmpty);
      expect(await repository.listMemories(), isEmpty);
    },
  );

  test('failed confirmation audit does not save the note', () async {
    final repository = _NoteRepository()..rejectConfirmedAudit = true;
    final controller = await _controller(repository);

    final result = await controller.saveNote('Still a draft.');

    expect(result?.success, isFalse);
    expect(await repository.listMemories(), isEmpty);
    expect(controller.isBusy, isFalse);
  });

  test(
    'owner invalidation during note approval prevents a later write',
    () async {
      final repository = _NoteRepository()..auditGate = Completer<void>();
      final controller = await _controller(repository);
      final save = controller.saveNote('Old owner draft.');
      controller.invalidateOwnerSession();
      repository.auditGate!.complete();

      expect(await save, isNull);
      expect(await repository.listMemories(), isEmpty);
    },
  );

  test(
    'uncompleting a task clears its persisted completion timestamp',
    () async {
      final repository = InMemoryNimmyRepository();
      final controller = await _controller(repository);
      final now = DateTime.now().toUtc();
      await repository.saveTask(
        NimmyTask(
          id: 'task',
          userId: 'local-user',
          title: 'Task',
          status: TaskStatus.done,
          completedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await controller.refresh();

      await controller.toggleTaskCompletion(controller.tasks.single);

      final saved = (await repository.listTasks()).single;
      expect(saved.status, TaskStatus.todo);
      expect(saved.completedAt, isNull);
      expect(NimmyTask.fromJson(saved.toJson()).completedAt, isNull);
    },
  );

  test('unchecking today clears a habit and allows a fresh check-in', () async {
    final repository = InMemoryNimmyRepository();
    final controller = await _controller(repository);
    final now = DateTime.now().toUtc();
    await repository.saveHabit(
      NimmyHabit(
        id: 'habit',
        userId: 'local-user',
        title: 'Habit',
        streakCount: 1,
        bestStreak: 1,
        lastCompletedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await controller.refresh();

    await controller.toggleHabitToday(controller.habits.single);
    final cleared = (await repository.listHabits()).single;
    expect(cleared.lastCompletedAt, isNull);
    expect(cleared.isCompletedToday, isFalse);
    expect(cleared.streakCount, 0);
    expect(NimmyHabit.fromJson(cleared.toJson()).lastCompletedAt, isNull);

    await controller.toggleHabitToday(controller.habits.single);
    expect(controller.habits.single.isCompletedToday, isTrue);
    expect(controller.habits.single.streakCount, 1);
  });
}
