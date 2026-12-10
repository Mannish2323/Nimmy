import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:nimmy/models/audit_event.dart';
import 'package:nimmy/models/calendar_event.dart';
import 'package:nimmy/models/goal.dart';
import 'package:nimmy/models/habit.dart';
import 'package:nimmy/models/memory.dart';
import 'package:nimmy/models/project.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/task.dart';
import 'package:nimmy/services/storage/cloud_sync_unavailable_exception.dart';
import 'package:nimmy/services/storage/hive_nimmy_repository.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/storage/nimmy_repository.dart';
import 'package:nimmy/services/storage/offline_first_nimmy_repository.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final old = _Records('Original', DateTime.utc(2026, 12, 8));
  final edited = _Records('Offline edit', DateTime.utc(2026, 12, 10));
  final blocked = throwsA(isA<CloudSyncUnavailableException>());

  group('Cloud sync safety gate', () {
    test('stale cloud cannot overwrite newer offline records', () async {
      final local = InMemoryNimmyRepository();
      final remote = InMemoryNimmyRepository();
      await edited.seed(local);
      await old.seed(remote);
      final localBefore = await _snapshot(local);
      final remoteBefore = await _snapshot(remote);
      final repository = OfflineFirstNimmyRepository(
        local: local,
        remote: remote,
      );

      await expectLater(repository.synchronize(), blocked);

      expect(await _snapshot(local), localBefore);
      expect(await _snapshot(remote), remoteBefore);
      expect(OfflineFirstNimmyRepository.isSynchronizationSupported, isFalse);
    });

    test('older local records cannot overwrite newer cloud records', () async {
      final local = InMemoryNimmyRepository();
      final remote = InMemoryNimmyRepository();
      await old.seed(local);
      await edited.seed(remote);
      final localBefore = await _snapshot(local);
      final remoteBefore = await _snapshot(remote);
      final repository = OfflineFirstNimmyRepository(
        local: local,
        remote: remote,
      );

      await expectLater(repository.synchronize(), blocked);

      expect(await _snapshot(local), localBefore);
      expect(await _snapshot(remote), remoteBefore);
    });

    test(
      'local-only records are not uploaded without a safe sync contract',
      () async {
        final local = InMemoryNimmyRepository();
        final remote = InMemoryNimmyRepository();
        await edited.seed(local);
        final repository = OfflineFirstNimmyRepository(
          local: local,
          remote: remote,
        );
        final before = await _snapshot(local);

        await expectLater(repository.synchronize(), blocked);

        expect(await _snapshot(local), before);
        expect(
          (await _snapshot(remote)).values.every((value) => value.isEmpty),
          isTrue,
        );
      },
    );

    test('repeated sync attempts do not access either store', () async {
      final local = _UnreachableRepository();
      final remote = _UnreachableRepository();
      final repository = OfflineFirstNimmyRepository(
        local: local,
        remote: remote,
      );

      await expectLater(repository.synchronize(), blocked);
      await expectLater(repository.synchronize(), blocked);

      expect(local.calls, 0);
      expect(remote.calls, 0);
    });

    test(
      'initialization preserves local data and never initializes remote',
      () async {
        final local = _InitializationProbe();
        final remote = _UnreachableRepository();
        await edited.seed(local);
        final before = await _snapshot(local);
        final repository = OfflineFirstNimmyRepository(
          local: local,
          remote: remote,
        );

        await expectLater(repository.initialize(), blocked);

        expect(local.initializations, 1);
        expect(remote.calls, 0);
        expect(await _snapshot(local), before);
      },
    );

    test('a local initialization failure is surfaced unchanged', () async {
      final failure = FileSystemException('Simulated local storage failure');
      final local = _InitializationProbe(failure: failure);
      final remote = _UnreachableRepository();
      final repository = OfflineFirstNimmyRepository(
        local: local,
        remote: remote,
      );

      await expectLater(repository.initialize(), throwsA(same(failure)));

      expect(remote.calls, 0);
    });

    test(
      'local fallback remains editable after the explicit sync failure',
      () async {
        final local = InMemoryNimmyRepository();
        final remote = _UnreachableRepository();
        await old.seed(local);
        final repository = OfflineFirstNimmyRepository(
          local: local,
          remote: remote,
        );
        await expectLater(repository.synchronize(), blocked);

        // The app keeps the local repository when synchronization is unavailable.
        await local.saveTask(edited.task);
        await local.saveMemory(edited.memory);
        await local.deleteGoal(old.goal.id);
        await local.deleteHabit(old.habit.id);

        expect((await local.findTaskById(old.task.id))?.title, 'Offline edit');
        expect(
          (await local.findMemoryByRequestId(old.memory.requestId))?.content,
          'Offline edit',
        );
        expect(await local.listGoals(), isEmpty);
        expect(await local.listHabits(), isEmpty);
        expect(remote.calls, 0);
      },
    );

    test(
      'local recovery reads keep filters and never contact remote',
      () async {
        final local = InMemoryNimmyRepository();
        final remote = _UnreachableRepository();
        await edited.seed(local);
        final repository = OfflineFirstNimmyRepository(
          local: local,
          remote: remote,
        );

        expect(await _snapshot(repository), await _snapshot(local));
        expect(
          await repository.findTaskById(edited.task.id),
          same(edited.task),
        );
        expect(
          await repository.findTaskByRequestId(edited.task.requestId!),
          same(edited.task),
        );
        expect(await repository.listTasks(status: TaskStatus.done), isEmpty);
        expect(
          await repository.listTasks(projectId: 'unrelated-project'),
          isEmpty,
        );
        expect(
          await repository.listMemories(query: 'unrelated-query'),
          isEmpty,
        );
        expect(
          await repository.findMemoryByRequestId(edited.memory.requestId),
          same(edited.memory),
        );
        expect(
          await repository.findReminderByRequestId(edited.reminder.requestId),
          same(edited.reminder),
        );
        expect(
          await repository.findCalendarEventById(edited.calendar.id),
          same(edited.calendar),
        );
        expect(
          await repository.findProjectById(edited.project.id),
          same(edited.project),
        );
        expect(
          await repository.listCalendarEventsForRange(
            DateTime.utc(2020),
            DateTime.utc(2021),
          ),
          isEmpty,
        );
        expect(await repository.listAuditEvents(limit: 0), isEmpty);
        expect(remote.calls, 0);
      },
    );

    final mutations = <String, Future<void> Function(NimmyRepository)>{
      'saveCalendarEvent': (repository) =>
          repository.saveCalendarEvent(edited.calendar),
      'deleteCalendarEvent': (repository) =>
          repository.deleteCalendarEvent(old.calendar.id),
      'saveReminder': (repository) => repository.saveReminder(edited.reminder),
      'deleteReminder': (repository) =>
          repository.deleteReminder(old.reminder.id),
      'saveMemory': (repository) => repository.saveMemory(edited.memory),
      'deleteMemory': (repository) => repository.deleteMemory(old.memory.id),
      'saveTask': (repository) => repository.saveTask(edited.task),
      'deleteTask': (repository) => repository.deleteTask(old.task.id),
      'saveProject': (repository) => repository.saveProject(edited.project),
      'deleteProject': (repository) => repository.deleteProject(old.project.id),
      'saveGoal': (repository) => repository.saveGoal(edited.goal),
      'deleteGoal': (repository) => repository.deleteGoal(old.goal.id),
      'saveHabit': (repository) => repository.saveHabit(edited.habit),
      'deleteHabit': (repository) => repository.deleteHabit(old.habit.id),
      'appendAuditEvent': (repository) =>
          repository.appendAuditEvent(edited.audit),
    };

    for (final mutation in mutations.entries) {
      test(
        '${mutation.key} rejects before partial local or remote writes',
        () async {
          final local = InMemoryNimmyRepository();
          final remote = _UnreachableRepository();
          await old.seed(local);
          final before = await _snapshot(local);
          final repository = OfflineFirstNimmyRepository(
            local: local,
            remote: remote,
          );

          await expectLater(mutation.value(repository), blocked);

          expect(await _snapshot(local), before);
          expect(remote.calls, 0);
        },
      );
    }
  });

  group('Real Hive storage close/reopen', () {
    const pathProviderChannel = MethodChannel(
      'plugins.flutter.io/path_provider',
    );
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'nimmy-sync-safeguards-',
      );
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProviderChannel,
        (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return directory.path;
          }
          throw MissingPluginException(
            'Unexpected path-provider method: ${call.method}',
          );
        },
      );
      expect(
        (await getApplicationDocumentsDirectory()).path,
        directory.path,
        reason: 'Hive tests must use the isolated temporary directory.',
      );
    });

    tearDown(() async {
      await Hive.close();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProviderChannel,
        null,
      );
      await directory.delete(recursive: true);
    });

    test(
      'offline edits persist after close/reopen despite stale cloud',
      () async {
        final local = HiveNimmyRepository();
        final remote = InMemoryNimmyRepository();
        await local.initialize();
        await old.seed(local);
        await old.seed(remote);
        await local.saveTask(edited.task);
        await local.saveMemory(edited.memory);
        final expected = await _snapshot(local);
        await expectLater(
          OfflineFirstNimmyRepository(
            local: local,
            remote: remote,
          ).synchronize(),
          blocked,
        );
        await Hive.close();

        final reopened = HiveNimmyRepository();
        await reopened.initialize();
        await expectLater(
          OfflineFirstNimmyRepository(
            local: reopened,
            remote: remote,
          ).synchronize(),
          blocked,
        );

        expect(await _snapshot(reopened), expected);
        expect(
          (await reopened.findTaskById(old.task.id))?.title,
          'Offline edit',
        );
        expect(
          (await reopened.findMemoryByRequestId(old.memory.requestId))?.content,
          'Offline edit',
        );
        expect((await remote.findTaskById(old.task.id))?.title, 'Original');
        expect(
          (await directory.list().toList()).whereType<File>().any(
            (file) => file.path.endsWith('.hive'),
          ),
          isTrue,
        );
      },
    );

    test('offline deletions are not resurrected after close/reopen', () async {
      final local = HiveNimmyRepository();
      final remote = InMemoryNimmyRepository();
      await local.initialize();
      await old.seed(local);
      await old.seed(remote);
      await local.deleteTask(old.task.id);
      await local.deleteMemory(old.memory.id);
      await local.deleteGoal(old.goal.id);
      await local.deleteHabit(old.habit.id);
      await Hive.close();

      final reopened = HiveNimmyRepository();
      await reopened.initialize();
      final repository = OfflineFirstNimmyRepository(
        local: reopened,
        remote: remote,
      );
      await expectLater(repository.synchronize(), blocked);
      await expectLater(repository.synchronize(), blocked);

      expect(await reopened.findTaskById(old.task.id), isNull);
      expect(
        await reopened.findMemoryByRequestId(old.memory.requestId),
        isNull,
      );
      expect(await reopened.listGoals(), isEmpty);
      expect(await reopened.listHabits(), isEmpty);
      expect(await remote.findTaskById(old.task.id), isNotNull);
      expect(
        await remote.findMemoryByRequestId(old.memory.requestId),
        isNotNull,
      );
      expect(await remote.listGoals(), hasLength(1));
      expect(await remote.listHabits(), hasLength(1));
    });
  });
}

class _UnreachableRepository implements NimmyRepository {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw StateError('Storage must not be contacted by the sync safety gate.');
  }
}

class _InitializationProbe extends InMemoryNimmyRepository {
  _InitializationProbe({this.failure});

  final FileSystemException? failure;
  int initializations = 0;

  @override
  Future<void> initialize() async {
    initializations++;
    if (failure != null) {
      throw failure!;
    }
  }
}

Future<Map<String, List<Map<String, dynamic>>>> _snapshot(
  NimmyRepository repository,
) async => {
  'calendar': (await repository.listCalendarEvents())
      .map((value) => value.toJson())
      .toList(),
  'reminders': (await repository.listReminders())
      .map((value) => value.toJson())
      .toList(),
  'memories': (await repository.listMemories())
      .map((value) => value.toJson())
      .toList(),
  'tasks': (await repository.listTasks())
      .map((value) => value.toJson())
      .toList(),
  'projects': (await repository.listProjects())
      .map((value) => value.toJson())
      .toList(),
  'goals': (await repository.listGoals())
      .map((value) => value.toJson())
      .toList(),
  'habits': (await repository.listHabits())
      .map((value) => value.toJson())
      .toList(),
  'audit': (await repository.listAuditEvents())
      .map((value) => value.toJson())
      .toList(),
};

class _Records {
  _Records(String title, DateTime updatedAt)
    : task = NimmyTask(
        id: 'task',
        userId: 'local-user',
        requestId: 'task-request',
        title: title,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      memory = NimmyMemory(
        id: 'memory',
        userId: 'local-user',
        requestId: 'memory-request',
        content: title,
        category: MemoryCategory.note,
        importance: MemoryImportance.normal,
        source: InteractionSource.text,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      goal = NimmyGoal(
        id: 'goal',
        userId: 'local-user',
        title: title,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      habit = NimmyHabit(
        id: 'habit',
        userId: 'local-user',
        title: title,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      project = NimmyProject(
        id: 'project',
        userId: 'local-user',
        title: title,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      calendar = NimmyCalendarEvent(
        id: 'calendar',
        userId: 'local-user',
        title: title,
        startTime: updatedAt,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      reminder = NimmyReminder(
        id: 'reminder',
        userId: 'local-user',
        requestId: 'reminder-request',
        title: title,
        scheduledAt: updatedAt,
        timezone: 'Asia/Kolkata',
        source: InteractionSource.text,
        status: ReminderStatus.pending,
        createdAt: _created,
        updatedAt: updatedAt,
      ),
      audit = AuditEvent(
        id: 'audit',
        userId: 'local-user',
        actionType: title,
        toolName: 'create_task',
        requestId: 'audit-request',
        source: InteractionSource.text,
        status: AuditStatus.executed,
        createdAt: updatedAt,
      );

  static final _created = DateTime.utc(2026, 12, 1);
  final NimmyTask task;
  final NimmyMemory memory;
  final NimmyGoal goal;
  final NimmyHabit habit;
  final NimmyProject project;
  final NimmyCalendarEvent calendar;
  final NimmyReminder reminder;
  final AuditEvent audit;

  Future<void> seed(NimmyRepository repository) async {
    await repository.saveTask(task);
    await repository.saveMemory(memory);
    await repository.saveGoal(goal);
    await repository.saveHabit(habit);
    await repository.saveProject(project);
    await repository.saveCalendarEvent(calendar);
    await repository.saveReminder(reminder);
    await repository.appendAuditEvent(audit);
  }
}
