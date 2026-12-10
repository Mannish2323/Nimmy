import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/goal.dart';
import 'package:nimmy/models/habit.dart';
import 'package:nimmy/services/storage/supabase_nimmy_repository.dart';
import 'package:supabase/supabase.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10);
  final goal = NimmyGoal(
    id: 'goal',
    userId: 'local-user',
    title: 'Goal',
    createdAt: now,
    updatedAt: now,
  );
  final habit = NimmyHabit(
    id: 'habit',
    userId: 'local-user',
    title: 'Habit',
    createdAt: now,
    updatedAt: now,
  );

  final operations =
      <String, Future<dynamic> Function(SupabaseNimmyRepository)>{
        'listGoals': (repository) => repository.listGoals(),
        'saveGoal': (repository) => repository.saveGoal(goal),
        'deleteGoal': (repository) => repository.deleteGoal(goal.id),
        'listHabits': (repository) => repository.listHabits(),
        'saveHabit': (repository) => repository.saveHabit(habit),
        'deleteHabit': (repository) => repository.deleteHabit(habit.id),
      };

  for (final operation in operations.entries) {
    test(
      '${operation.key} explicitly rejects unsupported cloud storage',
      () async {
        final client = _UnreachableSupabaseClient();
        final repository = SupabaseNimmyRepository(client);

        await expectLater(
          operation.value(repository),
          throwsA(
            isA<UnsupportedError>().having(
              (error) => error.message,
              'message',
              contains('not implemented'),
            ),
          ),
        );

        expect(client.calls, 0);
      },
    );
  }
}

class _UnreachableSupabaseClient implements SupabaseClient {
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    throw StateError('Unsupported collections must not access Supabase.');
  }
}
