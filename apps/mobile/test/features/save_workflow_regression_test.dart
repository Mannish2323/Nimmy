import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/notes/notes_screen.dart';
import 'package:nimmy/features/tasks/tasks_screen.dart';
import 'package:nimmy/models/goal.dart';
import 'package:nimmy/models/habit.dart';
import 'package:nimmy/models/memory.dart';
import 'package:nimmy/models/project.dart';
import 'package:nimmy/models/task.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/widgets/nimmy_dialog.dart';
import 'package:provider/provider.dart';

/// Only storage failures and latency are injected. Forms, controller, registry,
/// validation, writes and audit behavior remain the production implementations.
class _SaveRepository extends InMemoryNimmyRepository {
  String? failKind;
  Completer<void>? gate;
  final writes = <String, int>{};

  Future<void> _before(String kind) async {
    writes[kind] = (writes[kind] ?? 0) + 1;
    if (gate != null) await gate!.future;
    if (failKind == kind) throw StateError('Fixture storage unavailable');
  }

  @override
  Future<void> saveTask(NimmyTask task) async {
    await _before('task');
    await super.saveTask(task);
  }

  @override
  Future<void> saveProject(NimmyProject project) async {
    await _before('project');
    await super.saveProject(project);
  }

  @override
  Future<void> saveGoal(NimmyGoal goal) async {
    await _before('goal');
    await super.saveGoal(goal);
  }

  @override
  Future<void> saveHabit(NimmyHabit habit) async {
    await _before('habit');
    await super.saveHabit(habit);
  }

  @override
  Future<void> saveMemory(NimmyMemory memory) async {
    await _before('memory');
    await super.saveMemory(memory);
  }

  Future<int> count(String kind) async => switch (kind) {
    'task' => (await listTasks()).length,
    'project' => (await listProjects()).length,
    'goal' => (await listGoals()).length,
    'habit' => (await listHabits()).length,
    _ => (await listMemories()).length,
  };
}

Future<NimmyController> _mount(
  WidgetTester tester,
  _SaveRepository repository, {
  ProductivityTab tab = ProductivityTab.tasks,
  bool notes = false,
}) async {
  tester.view.physicalSize = const Size(480, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  await tester.pumpWidget(
    ChangeNotifierProvider<NimmyController>.value(
      value: controller,
      child: MaterialApp(
        theme: JadugarTheme.magicalTheme,
        home: notes
            ? const NotesScreen()
            : Scaffold(body: TasksScreen(initialTab: tab)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  for (final item in const [
    ('task', ProductivityTab.tasks, 'Task Title', 'Add Task', 'Task created'),
    (
      'project',
      ProductivityTab.projects,
      'Project Name',
      'Create',
      'Project created',
    ),
    ('goal', ProductivityTab.goals, 'Goal Title', 'Create', 'Goal created'),
    (
      'habit',
      ProductivityTab.habits,
      'Habit Name (e.g. Read 20 mins)',
      'Create',
      'Habit created',
    ),
  ]) {
    testWidgets(
      '${item.$1} waits for storage, retains failed draft and retries once',
      (tester) async {
        final repository = _SaveRepository()
          ..failKind = item.$1
          ..gate = Completer<void>();
        await _mount(tester, repository, tab: item.$2);
        await _tap(tester, find.byTooltip('Create new item'));
        final title = '${item.$1} draft';
        await tester.enterText(_field(item.$3), title);
        final save = find.text(item.$4);
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.tap(save);
        await tester.pump();
        expect(repository.writes[item.$1], 1);
        expect(find.text(item.$5), findsNothing);
        expect(_field(item.$3), findsOneWidget);
        expect(find.text('Saving…'), findsOneWidget);

        repository.gate!.complete();
        await tester.pumpAndSettle();
        expect(await repository.count(item.$1), 0);
        expect(
          tester.widget<TextField>(_field(item.$3)).controller!.text,
          title,
        );
        expect(find.text(item.$5), findsNothing);
        expect(
          find.byKey(
            Key(
              item.$1 == 'task' ? 'task-save-error' : 'productivity-save-error',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        repository.failKind = null;
        await _tap(tester, find.text(item.$4));
        expect(await repository.count(item.$1), 1);
        expect(repository.writes[item.$1], 2);
        expect(_field(item.$3), findsNothing);
        expect(find.text(item.$5), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('task edit reports failure without losing the edited title', (
    tester,
  ) async {
    final repository = _SaveRepository();
    final now = DateTime.now().toUtc();
    await repository.saveTask(
      NimmyTask(
        id: 'existing-task',
        userId: 'local-user',
        title: 'Original task',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final controller = await _mount(tester, repository);
    repository.failKind = 'task';
    await _tap(tester, find.byType(PopupMenuButton<String>));
    await _tap(tester, find.text('Edit'));
    await tester.enterText(_field('Task Title'), 'Edited task');
    await _tap(tester, find.text('Save'));

    expect(find.byType(NimmyDialog), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('Task Title')).controller!.text,
      'Edited task',
    );
    expect(find.byKey(const Key('productivity-save-error')), findsOneWidget);
    expect((await repository.listTasks()).single.title, 'Original task');
    expect(find.text('Task updated'), findsNothing);
    expect(tester.takeException(), isNull);

    repository.failKind = null;
    await _tap(tester, find.text('Save'));
    expect(controller.tasks.single.title, 'Edited task');
    expect(find.byType(NimmyDialog), findsNothing);
    expect(find.text('Task updated'), findsOneWidget);
  });

  testWidgets(
    'note write failure keeps literal draft and supports one successful retry',
    (tester) async {
      final repository = _SaveRepository()
        ..failKind = 'memory'
        ..gate = Completer<void>();
      await _mount(tester, repository, notes: true);
      await _tap(tester, find.text('Write Note'));
      const content = 'Project goal?\nPreserve this punctuation!';
      final editor = find.byKey(const Key('note-content'));
      await tester.enterText(editor, content);
      await tester.tap(find.text('Save Note'));
      await tester.tap(find.text('Save Note'));
      await tester.pump();
      expect(repository.writes['memory'], 1);
      expect(editor, findsOneWidget);
      expect(tester.widget<TextField>(editor).readOnly, isTrue);

      repository.gate!.complete();
      await tester.pumpAndSettle();
      expect(await repository.listMemories(), isEmpty);
      expect(tester.widget<TextField>(editor).controller!.text, content);
      expect(find.byKey(const Key('note-save-error')), findsOneWidget);
      expect(tester.takeException(), isNull);

      repository.failKind = null;
      await _tap(tester, find.text('Save Note'));
      expect(editor, findsNothing);
      final note = (await repository.listMemories()).single;
      expect(note.content, content);
      expect(note.category, MemoryCategory.note);
      expect(repository.writes['memory'], 2);
    },
  );

  testWidgets('note editor never confirms an unrelated review', (tester) async {
    final repository = _SaveRepository();
    final controller = await _mount(tester, repository, notes: true);
    await controller.submitCommand('add task not approved here');
    final pending = controller.pendingProposal;
    await _tap(tester, find.text('Write Note'));
    final editor = find.byKey(const Key('note-content'));
    await tester.enterText(editor, 'My actual note.');
    await _tap(tester, find.text('Save Note'));

    expect(identical(controller.pendingProposal, pending), isTrue);
    expect(await repository.listTasks(), isEmpty);
    expect(await repository.listMemories(), isEmpty);
    expect(editor, findsOneWidget);
    expect(
      tester.widget<TextField>(editor).controller!.text,
      'My actual note.',
    );
    expect(
      find.text('Finish or cancel the current interaction first.'),
      findsOneWidget,
    );
  });
}
