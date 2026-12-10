import '../../models/audit_event.dart';
import '../../models/calendar_event.dart';
import '../../models/goal.dart';
import '../../models/habit.dart';
import '../../models/memory.dart';
import '../../models/project.dart';
import '../../models/reminder.dart';
import '../../models/task.dart';
import 'cloud_sync_unavailable_exception.dart';
import 'nimmy_repository.dart';

/// Safety gate for the former unconditional merge-and-upload implementation.
///
/// The storage contract has no durable pending mutations, deletion tombstones,
/// or server-enforced conflict checks. A merge could overwrite a newer offline
/// edit, and pushing local data first could overwrite a newer cloud edit.
/// Until those guarantees exist, callers must use [local] for on-device work.
///
/// Reads remain available for recovery. Initialization, synchronization, and
/// mutations explicitly fail; no method invokes [remote]. Failed mutations do
/// not partially save locally. This adapter does not queue work for retry.
class OfflineFirstNimmyRepository implements NimmyRepository {
  OfflineFirstNimmyRepository({required this.local, required this.remote});

  /// Capability declaration, not an opt-in flag for an unsafe sync path.
  static const isSynchronizationSupported = false;

  final NimmyRepository local;
  final NimmyRepository remote;

  @override
  Future<void> initialize() async {
    await local.initialize();
    await synchronize();
  }

  Future<void> synchronize() async {
    throw const CloudSyncUnavailableException();
  }

  @override
  Future<List<NimmyCalendarEvent>> listCalendarEvents() =>
      local.listCalendarEvents();

  @override
  Future<NimmyCalendarEvent?> findCalendarEventById(String id) =>
      local.findCalendarEventById(id);

  @override
  Future<void> saveCalendarEvent(NimmyCalendarEvent event) => _rejectMutation();

  @override
  Future<void> deleteCalendarEvent(String id) => _rejectMutation();

  @override
  Future<List<NimmyCalendarEvent>> listCalendarEventsForRange(
    DateTime start,
    DateTime end,
  ) => local.listCalendarEventsForRange(start, end);

  @override
  Future<List<NimmyReminder>> listReminders() => local.listReminders();

  @override
  Future<NimmyReminder?> findReminderByRequestId(String requestId) =>
      local.findReminderByRequestId(requestId);

  @override
  Future<void> saveReminder(NimmyReminder reminder) => _rejectMutation();

  @override
  Future<void> deleteReminder(String id) => _rejectMutation();

  @override
  Future<List<NimmyMemory>> listMemories({String query = ''}) =>
      local.listMemories(query: query);

  @override
  Future<NimmyMemory?> findMemoryByRequestId(String requestId) =>
      local.findMemoryByRequestId(requestId);

  @override
  Future<void> saveMemory(NimmyMemory memory) => _rejectMutation();

  @override
  Future<void> deleteMemory(String id) => _rejectMutation();

  @override
  Future<List<NimmyTask>> listTasks({String? projectId, TaskStatus? status}) =>
      local.listTasks(projectId: projectId, status: status);

  @override
  Future<NimmyTask?> findTaskById(String id) => local.findTaskById(id);

  @override
  Future<NimmyTask?> findTaskByRequestId(String requestId) =>
      local.findTaskByRequestId(requestId);

  @override
  Future<void> saveTask(NimmyTask task) => _rejectMutation();

  @override
  Future<void> deleteTask(String id) => _rejectMutation();

  @override
  Future<List<NimmyProject>> listProjects() => local.listProjects();

  @override
  Future<NimmyProject?> findProjectById(String id) => local.findProjectById(id);

  @override
  Future<void> saveProject(NimmyProject project) => _rejectMutation();

  @override
  Future<void> deleteProject(String id) => _rejectMutation();

  @override
  Future<List<NimmyGoal>> listGoals() => local.listGoals();

  @override
  Future<void> saveGoal(NimmyGoal goal) => _rejectMutation();

  @override
  Future<void> deleteGoal(String id) => _rejectMutation();

  @override
  Future<List<NimmyHabit>> listHabits() => local.listHabits();

  @override
  Future<void> saveHabit(NimmyHabit habit) => _rejectMutation();

  @override
  Future<void> deleteHabit(String id) => _rejectMutation();

  @override
  Future<List<AuditEvent>> listAuditEvents({int limit = 100}) =>
      local.listAuditEvents(limit: limit);

  @override
  Future<void> appendAuditEvent(AuditEvent event) => _rejectMutation();

  Future<void> _rejectMutation() async {
    throw const CloudSyncUnavailableException();
  }
}
