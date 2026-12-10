import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/audit_event.dart';
import '../../models/calendar_event.dart';
import '../../models/goal.dart';
import '../../models/habit.dart';
import '../../models/memory.dart';
import '../../models/nimmy_state.dart';
import '../../models/project.dart';
import '../../models/reminder.dart';
import '../../models/task.dart';
import '../../models/tool_action.dart';
import '../../services/ai/intent_parser.dart';
import '../../services/storage/nimmy_repository.dart';
import '../../services/tools/tool_registry.dart';
import '../logging/nimmy_logger.dart';
import '../network/api_client.dart';

class NimmyChatTurn {
  const NimmyChatTurn({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
    this.intent,
    this.toolSummary,
    this.isError = false,
  });

  final String id;
  final String role; // 'user' | 'assistant'
  final String text;
  final DateTime timestamp;
  final String? intent;
  final String? toolSummary;
  final bool isError;
}

class NimmyController extends ChangeNotifier {
  NimmyController({
    required NimmyRepository repository,
    required NimmyIntentParser intentParser,
    required ToolRegistry toolRegistry,
    NimmyApiClient? apiClient,
    String? Function()? accessTokenProvider,
    String? deviceId,
    String timezone = 'Asia/Kolkata',
    bool cloudConfigured = false,
    Clock? clock,
    Uuid? uuid,
  }) : _repository = repository,
       _intentParser = intentParser,
       _toolRegistry = toolRegistry,
       _apiClient = apiClient,
       _accessTokenProvider = accessTokenProvider,
       _deviceId = deviceId,
       _timezone = timezone,
       _cloudConfigured = cloudConfigured,
       _clock = clock ?? DateTime.now,
       _uuid = uuid ?? const Uuid(),
       _sessionId = 'mobile-${(uuid ?? const Uuid()).v4()}';

  NimmyRepository _repository;
  final NimmyIntentParser _intentParser;
  ToolRegistry _toolRegistry;
  final NimmyApiClient? _apiClient;
  final String? Function()? _accessTokenProvider;
  final String? _deviceId;
  final String _timezone;
  final Clock _clock;
  final Uuid _uuid;
  final String _sessionId;
  bool _cloudConfigured;

  bool get cloudConfigured => _cloudConfigured;

  List<NimmyCalendarEvent> _calendarEvents = const [];
  List<NimmyReminder> _reminders = const [];
  List<NimmyMemory> _memories = const [];
  List<NimmyTask> _tasks = const [];
  List<NimmyProject> _projects = const [];
  List<NimmyGoal> _goals = const [];
  List<NimmyHabit> _habits = const [];
  List<AuditEvent> _auditEvents = const [];
  final List<NimmyChatTurn> _conversationHistory = [];
  DateTime _selectedCalendarDate = DateTime.now();

  NimmyOrbState _orbState = NimmyOrbState.idle;
  ToolProposal? _pendingProposal;
  String _assistantMessage =
      'Tell me what you want to remember, schedule, or accomplish.';
  String? _warning;
  bool _isBusy = false;
  bool _aiBrainReachable = false;

  List<NimmyCalendarEvent> get calendarEvents =>
      List.unmodifiable(_calendarEvents);
  DateTime get selectedCalendarDate => _selectedCalendarDate;
  void selectCalendarDate(DateTime date) {
    _selectedCalendarDate = date;
    notifyListeners();
  }

  List<NimmyCalendarEvent> get eventsForSelectedDate {
    return _calendarEvents.where((event) {
      final local = event.startTime.toLocal();
      return local.year == _selectedCalendarDate.year &&
          local.month == _selectedCalendarDate.month &&
          local.day == _selectedCalendarDate.day;
    }).toList();
  }

  List<NimmyReminder> get remindersForSelectedDate {
    return _reminders.where((reminder) {
      final local = reminder.scheduledAt.toLocal();
      return local.year == _selectedCalendarDate.year &&
          local.month == _selectedCalendarDate.month &&
          local.day == _selectedCalendarDate.day;
    }).toList();
  }

  List<NimmyTask> get tasksForSelectedDate {
    return _tasks.where((task) {
      if (task.dueDate == null) return false;
      final local = task.dueDate!.toLocal();
      return local.year == _selectedCalendarDate.year &&
          local.month == _selectedCalendarDate.month &&
          local.day == _selectedCalendarDate.day;
    }).toList();
  }

  List<NimmyReminder> get reminders => List.unmodifiable(_reminders);
  List<NimmyMemory> get memories => List.unmodifiable(_memories);
  List<NimmyTask> get tasks => List.unmodifiable(_tasks);
  List<NimmyProject> get projects => List.unmodifiable(_projects);
  List<NimmyGoal> get goals => List.unmodifiable(_goals);
  List<NimmyHabit> get habits => List.unmodifiable(_habits);
  List<AuditEvent> get auditEvents => List.unmodifiable(_auditEvents);
  List<NimmyChatTurn> get conversationHistory =>
      List.unmodifiable(_conversationHistory);

  NimmyOrbState get orbState => _orbState;
  ToolProposal? get pendingProposal => _pendingProposal;
  String get assistantMessage => _assistantMessage;
  String? get warning => _warning;
  bool get isBusy => _isBusy;
  bool get isLocalOnly => !cloudConfigured;
  bool get aiBrainReachable => _aiBrainReachable;

  int get pendingReminderCount => _reminders
      .where(
        (item) =>
            item.status == ReminderStatus.pending &&
            item.scheduledAt.isAfter(_clock().toUtc()),
      )
      .length;

  int get pendingTaskCount => _tasks.where((t) => !t.isCompleted).length;

  NimmyReminder? get nextReminder {
    for (final reminder in _reminders) {
      if (reminder.status == ReminderStatus.pending &&
          reminder.scheduledAt.isAfter(_clock().toUtc())) {
        return reminder;
      }
    }
    return null;
  }

  Future<void> initialize() => refresh();

  Future<void> refresh() async {
    _calendarEvents = await _repository.listCalendarEvents();
    _reminders = await _repository.listReminders();
    _memories = await _repository.listMemories();
    _tasks = await _repository.listTasks();
    _projects = await _repository.listProjects();
    _goals = await _repository.listGoals();
    _habits = await _repository.listHabits();
    _auditEvents = await _repository.listAuditEvents();
    notifyListeners();
  }

  Future<void> updateRepository({
    required NimmyRepository repository,
    required ToolRegistry toolRegistry,
    required bool cloudConfigured,
  }) async {
    _repository = repository;
    _toolRegistry = toolRegistry;
    _cloudConfigured = cloudConfigured;
    await refresh();
  }

  Future<IntentParseResult> submitCommand(
    String text, {
    InteractionSource source = InteractionSource.text,
    Map<String, dynamic> auditMetadata = const {},
  }) async {
    if (_isBusy) {
      return const IntentParseResult.error(
        'Nimmy is already handling another action.',
      );
    }
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const IntentParseResult.clarification(
        'Tell me what you want me to remember, schedule, or accomplish.',
      );
    }

    _isBusy = true;
    try {
      NimmyLogger.info(
        'Command submitted',
        category: LogCategory.voice,
        context: {'source': source.name, 'characterCount': trimmed.length},
      );
      _warning = null;
      _pendingProposal = null;
      _orbState = NimmyOrbState.understanding;
      _assistantMessage = 'Thinking…';
      _appendTurn(role: 'user', text: trimmed);
      notifyListeners();

      // 1. Try AI Brain service first when wired (multi-turn, Gemini, Hinglish, context)
      if (_apiClient != null) {
        final aiOutcome = await _trySubmitViaAiBrain(
          trimmed,
          source: source,
          auditMetadata: auditMetadata,
        );
        if (aiOutcome != null) {
          return aiOutcome;
        }
      }

      // 2. Local offline cognitive fallback: structured local intent parser first
      final localResult = _intentParser.parse(trimmed, source: source);
      if (localResult.hasProposal) {
        final proposal = localResult.proposal!;
        return await _stageProposal(
          proposal,
          source: source,
          auditMetadata: auditMetadata,
          customResult: localResult,
        );
      }

      // 3. Offline advisory for read-only "what should I do now" / "plan my day" / "what happened"
      final offlineReply = _handleOfflineAdvisory(trimmed);
      if (offlineReply != null) {
        _orbState = NimmyOrbState.idle;
        _assistantMessage = offlineReply;
        _appendTurn(role: 'assistant', text: offlineReply, intent: 'offline_advisory');
        notifyListeners();
        return const IntentParseResult.error('');
      }

      NimmyLogger.warn(
        'Intent parsing failed to produce proposal',
        category: LogCategory.ai,
        context: {
          'error': localResult.error,
          'clarification': localResult.clarification,
        },
      );
      _orbState = NimmyOrbState.error;
      _assistantMessage =
          localResult.clarification ??
          localResult.error ??
          'I could not understand that request.';
      _appendTurn(
        role: 'assistant',
        text: _assistantMessage,
        isError: localResult.clarification == null,
      );
      notifyListeners();
      return localResult;
    } finally {
      _isBusy = false;
    }
  }

  Future<IntentParseResult?> _trySubmitViaAiBrain(
    String text, {
    required InteractionSource source,
    required Map<String, dynamic> auditMetadata,
  }) async {
    try {
      final historyPayload = _conversationHistory
          .skip(_conversationHistory.length > 10 ? _conversationHistory.length - 10 : 0)
          .map((t) => {'role': t.role, 'content': t.text})
          .toList();

      final contextPayload = {
        'tasks': _tasks
            .take(15)
            .map(
              (t) => {
                'id': t.id,
                'title': t.title,
                'priority': t.priority.name,
                'status': t.status.toDbString(),
                'due_date': t.dueDate?.toUtc().toIso8601String(),
              },
            )
            .toList(),
        'reminders': _reminders
            .take(15)
            .map(
              (r) => {
                'id': r.id,
                'title': r.title,
                'scheduled_at': r.scheduledAt.toUtc().toIso8601String(),
                'status': r.status.name,
              },
            )
            .toList(),
        'retrieved_memories': _memories
            .take(10)
            .map(
              (m) => {
                'id': m.id,
                'category': m.category.name,
                'content': m.content,
              },
            )
            .toList(),
      };

      final response = await _apiClient!.sendChatConversation(
        historyPayload,
        accessToken: _accessTokenProvider?.call(),
        deviceId: _deviceId,
        sessionId: _sessionId,
        timezone: _timezone,
        source: source.name,
        context: contextPayload,
      );
      _aiBrainReachable = true;

      if (response.toolProposals.isNotEmpty) {
        final mapped = _mapAiProposal(
          response.toolProposals.first,
          originalText: text,
          source: source,
        );
        if (mapped != null) {
          return await _stageProposal(
            mapped,
            source: source,
            auditMetadata: auditMetadata,
            assistantPrompt: response.reply,
          );
        }
      }

      if (response.clarification != null && response.clarification!.isNotEmpty) {
        _orbState = NimmyOrbState.idle;
        _assistantMessage = response.clarification!;
        _appendTurn(
          role: 'assistant',
          text: response.clarification!,
          intent: response.intent,
        );
        notifyListeners();
        return IntentParseResult.clarification(response.clarification!);
      }

      _orbState = NimmyOrbState.idle;
      _assistantMessage = response.reply;
      _appendTurn(
        role: 'assistant',
        text: response.reply,
        intent: response.intent,
      );
      notifyListeners();
      return IntentParseResult.error('');
    } on NimmyApiException catch (e) {
      _aiBrainReachable = false;
      NimmyLogger.warn(
        'AI Brain unreachable; falling back to local cognitive parser',
        category: LogCategory.ai,
        error: e,
      );
      return null;
    } catch (e, st) {
      _aiBrainReachable = false;
      NimmyLogger.log(
        LogLevel.warn,
        'Unexpected AI Brain error; falling back to local parser',
        category: LogCategory.ai,
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  Future<IntentParseResult> _stageProposal(
    ToolProposal proposal, {
    required InteractionSource source,
    required Map<String, dynamic> auditMetadata,
    IntentParseResult? customResult,
    String? assistantPrompt,
  }) async {
    try {
      await _toolRegistry.audit(
        proposal,
        AuditStatus.proposed,
        metadata: {...auditMetadata, 'input': proposal.input.toJson()},
      );
      _pendingProposal = proposal;
      _orbState = NimmyOrbState.confirming;
      _assistantMessage =
          assistantPrompt ?? 'Here’s what I understood. Please confirm it.';
      _appendTurn(
        role: 'assistant',
        text: _assistantMessage,
        intent: proposal.intent.name,
        toolSummary: proposal.toolName,
      );
      await refresh();
      return customResult ?? IntentParseResult.proposal(proposal);
    } catch (e, st) {
      NimmyLogger.error(
        'Failed to audit proposal',
        category: LogCategory.tool,
        error: e,
        stackTrace: st,
      );
      _orbState = NimmyOrbState.error;
      _assistantMessage =
          'I understood you, but I could not prepare the action. Nothing was changed.';
      _appendTurn(role: 'assistant', text: _assistantMessage, isError: true);
      notifyListeners();
      return const IntentParseResult.error(
        'I understood you, but I could not prepare the action. Nothing was changed.',
      );
    }
  }

  ToolProposal? _mapAiProposal(
    AiToolProposalPayload payload, {
    required String originalText,
    required InteractionSource source,
  }) {
    final args = payload.arguments;
    final reqId = payload.requestId.isNotEmpty ? payload.requestId : _uuid.v4();
    switch (payload.toolName) {
      case 'create_reminder':
        final title = (args['title'] as String? ?? '').trim();
        final schedRaw = args['scheduled_at'] as String?;
        final scheduled = schedRaw != null ? DateTime.tryParse(schedRaw) : null;
        if (title.isEmpty || scheduled == null) return null;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.createReminder,
          toolName: 'create_reminder',
          input: CreateReminderInput(
            title: title,
            scheduledAt: scheduled.toUtc(),
            timezone: args['timezone'] as String? ?? _timezone,
            recurrence: args['recurrence'] as String?,
            notes: args['notes'] as String?,
          ),
          source: source,
          originalText: originalText,
        );
      case 'save_memory':
        final content = (args['content'] as String? ?? '').trim();
        if (content.isEmpty) return null;
        final catStr = (args['category'] as String? ?? 'note').toLowerCase();
        final category = MemoryCategory.values.firstWhere(
          (c) => c.name == catStr,
          orElse: () => MemoryCategory.note,
        );
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.saveMemory,
          toolName: 'save_memory',
          input: SaveMemoryInput(
            content: content,
            category: category,
            importance: MemoryImportance.normal,
          ),
          source: source,
          originalText: originalText,
        );
      case 'create_task':
        final title = (args['title'] as String? ?? '').trim();
        if (title.isEmpty) return null;
        final dueRaw = args['due_date'] as String?;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.createTask,
          toolName: 'create_task',
          input: CreateTaskInput(
            title: title,
            priority: TaskPriority.fromString(args['priority'] as String?),
            dueDate: dueRaw != null ? DateTime.tryParse(dueRaw) : null,
            description: args['description'] as String?,
            timezone: _timezone,
          ),
          source: source,
          originalText: originalText,
        );
      case 'complete_task':
        var taskId = (args['task_id'] as String? ?? '').trim();
        if (taskId.isEmpty) {
          final query = (args['title_query'] as String? ?? '').toLowerCase();
          final match = _tasks.where(
            (t) => t.title.toLowerCase().contains(query) && !t.isCompleted,
          );
          if (match.isNotEmpty) taskId = match.first.id;
        }
        if (taskId.isEmpty) return null;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.completeTask,
          toolName: 'complete_task',
          input: CompleteTaskInput(taskId: taskId),
          source: source,
          originalText: originalText,
        );
      case 'reschedule_task':
        var taskId = (args['task_id'] as String? ?? '').trim();
        if (taskId.isEmpty) {
          final query = (args['title_query'] as String? ?? '').toLowerCase();
          final match = _tasks.where((t) => t.title.toLowerCase().contains(query));
          if (match.isNotEmpty) taskId = match.first.id;
        }
        final dueRaw = args['new_due_date'] as String?;
        final due = dueRaw != null ? DateTime.tryParse(dueRaw) : null;
        if (taskId.isEmpty || due == null) return null;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.rescheduleTask,
          toolName: 'reschedule_task',
          input: RescheduleTaskInput(
            taskId: taskId,
            newDueDate: due,
            reason: args['reason'] as String?,
          ),
          source: source,
          originalText: originalText,
        );
      case 'create_calendar_event':
        final title = (args['title'] as String? ?? '').trim();
        final startRaw = args['start_time'] as String?;
        final start = startRaw != null ? DateTime.tryParse(startRaw) : null;
        if (title.isEmpty || start == null) return null;
        final endRaw = args['end_time'] as String?;
        final evTypeStr = (args['event_type'] as String? ?? 'personal').toLowerCase();
        final evType = EventType.values.firstWhere(
          (e) => e.name == evTypeStr,
          orElse: () => EventType.personal,
        );
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.createCalendarEvent,
          toolName: 'create_calendar_event',
          input: CreateCalendarEventInput(
            title: title,
            startTime: start,
            endTime: endRaw != null ? DateTime.tryParse(endRaw) : null,
            eventType: evType,
            location: args['location'] as String?,
          ),
          source: source,
          originalText: originalText,
        );
      case 'create_note':
        final content = (args['content'] as String? ?? '').trim();
        if (content.isEmpty) return null;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.createNote,
          toolName: 'create_note',
          input: CreateNoteInput(
            title: args['title'] as String? ?? '',
            content: content,
          ),
          source: source,
          originalText: originalText,
        );
      case 'launch_app':
        final appName = (args['app_name'] as String? ?? '').trim();
        final pkg = (args['package_name'] as String? ?? '').trim();
        if (appName.isEmpty || pkg.isEmpty) return null;
        return ToolProposal(
          requestId: reqId,
          intent: NimmyIntent.launchApp,
          toolName: 'launch_app',
          input: LaunchAppInput(appName: appName, packageName: pkg),
          source: source,
          originalText: originalText,
        );
      default:
        return null;
    }
  }

  String? _handleOfflineAdvisory(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('what should i do') || lower.contains('abhi kya karu')) {
      final open = _tasks.where((t) => !t.isCompleted).toList()
        ..sort((a, b) => b.priority.index.compareTo(a.priority.index));
      if (open.isNotEmpty) {
        final top = open.first;
        return 'Offline priority advice: Focus on "${top.title}" (${top.priority.name.toUpperCase()} priority).';
      }
      final next = nextReminder;
      if (next != null) {
        return 'No pending tasks. Your next reminder is "${next.title}".';
      }
      return 'You have no open tasks or upcoming reminders locally.';
    }
    if (lower.contains('what happened') || lower.contains('kal kya hua')) {
      return 'Locally recorded: ${_tasks.where((t) => t.isCompleted).length} completed tasks, ${_reminders.length} reminders, and ${_memories.length} memories.';
    }
    return null;
  }

  void _appendTurn({
    required String role,
    required String text,
    String? intent,
    String? toolSummary,
    bool isError = false,
  }) {
    _conversationHistory.add(
      NimmyChatTurn(
        id: _uuid.v4(),
        role: role,
        text: text,
        timestamp: _clock().toLocal(),
        intent: intent,
        toolSummary: toolSummary,
        isError: isError,
      ),
    );
  }

  Future<String> submitCorrection({
    required String originalText,
    required String correctedText,
    String category = 'wrong_interpretation',
  }) async {
    String? serverAck;
    if (_apiClient != null) {
      serverAck = await _apiClient.submitCorrection(
        originalData: originalText,
        correctedData: correctedText,
        context: category,
        sessionId: _sessionId,
        accessToken: _accessTokenProvider?.call(),
        deviceId: _deviceId,
      );
    }
    final ack = serverAck ??
        'Understood. I logged your correction: "$correctedText" instead of "$originalText".';
    _assistantMessage = ack;
    _appendTurn(role: 'assistant', text: ack, intent: 'correction');
    notifyListeners();
    return ack;
  }

  Future<ToolExecutionResult?> confirmPending({
    Map<String, dynamic> auditMetadata = const {},
    ToolProposal? expectedProposal,
    CreateReminderInput? reviewedReminder,
  }) async {
    final pending = _pendingProposal;
    if (pending == null ||
        _isBusy ||
        (expectedProposal != null && !identical(expectedProposal, pending))) {
      return null;
    }
    if (reviewedReminder != null &&
        (expectedProposal == null || pending.input is! CreateReminderInput)) {
      return null;
    }
    final proposal = reviewedReminder == null ? pending : ToolProposal(
      requestId: pending.requestId, intent: pending.intent, toolName: pending.toolName,
      input: reviewedReminder, source: pending.source, originalText: pending.originalText,
    );

    _isBusy = true;
    _orbState = NimmyOrbState.executing;
    _assistantMessage = 'Completing that now…';
    _warning = null;
    notifyListeners();

    NimmyLogger.info(
      'Executing confirmed proposal: ${proposal.toolName}',
      category: LogCategory.tool,
    );
    try {
      await _toolRegistry.audit(
        proposal,
        AuditStatus.confirmed,
        metadata: auditMetadata,
      );
      final result = await _toolRegistry.execute(proposal, confirmed: true);
      if (_apiClient != null && result.success) {
        await _apiClient.syncToolExecution(
          requestId: proposal.requestId,
          toolName: proposal.toolName,
          arguments: proposal.input.toJson(),
          confirmed: true,
          source: proposal.source.name,
          accessToken: _accessTokenProvider?.call(),
          deviceId: _deviceId,
        );
      }
      _pendingProposal = null;
      _assistantMessage = result.message;
      _warning = result.warning;
      _orbState = result.success ? NimmyOrbState.success : NimmyOrbState.error;
      _appendTurn(
        role: 'assistant',
        text: result.message,
        intent: proposal.intent.name,
        toolSummary: result.success ? '${proposal.toolName} executed' : null,
        isError: !result.success,
      );
      NimmyLogger.info(
        'Tool execution finished: success=${result.success}',
        category: LogCategory.tool,
        context: {
          'tool': proposal.toolName,
          'success': result.success,
          'message': result.message,
        },
      );
      await refresh();
      return result;
    } catch (e, st) {
      NimmyLogger.error(
        'Tool execution exception',
        category: LogCategory.tool,
        error: e,
        stackTrace: st,
      );
      _pendingProposal = null;
      _orbState = NimmyOrbState.error;
      _assistantMessage = 'I understood the request, but nothing was changed.';
      _appendTurn(role: 'assistant', text: _assistantMessage, isError: true);
      notifyListeners();
      return null;
    } finally {
      _isBusy = false;
    }
  }

  Future<void> cancelPending({String? reason}) async {
    final proposal = _pendingProposal;
    if (proposal == null) return;
    try {
      await _toolRegistry.audit(
        proposal,
        AuditStatus.cancelled,
        metadata: {if (reason != null) 'reason': reason},
      );
      if (_apiClient != null) {
        await _apiClient.syncToolCancellation(
          requestId: proposal.requestId,
          toolName: proposal.toolName,
          source: proposal.source.name,
          reason: reason,
          accessToken: _accessTokenProvider?.call(),
          deviceId: _deviceId,
        );
      }
    } catch (_) {
      // Best-effort audit on user cancellation
    }
    _pendingProposal = null;
    _orbState = NimmyOrbState.idle;
    _assistantMessage = 'Cancelled. Nothing was changed.';
    _appendTurn(role: 'assistant', text: _assistantMessage);
    await refresh();
  }

  Future<dynamic> automationRequest(String path, {Map<String, dynamic>? body}) {
    final api = _apiClient;
    if (api == null) throw StateError('Connect AI Brain to manage automations.');
    return api.automationRequest(path, body: body,
      accessToken: _accessTokenProvider?.call(), deviceId: _deviceId);
  }

  // --- Task Operations ---

  Future<void> createTask({
    required String title,
    TaskPriority priority = TaskPriority.medium,
    DateTime? dueDate,
    String? projectId,
    String? description,
    List<String> tags = const [],
  }) async {
    final now = _clock().toUtc();
    final task = NimmyTask(
      id: _uuid.v4(),
      userId: _toolRegistry.userId,
      projectId: projectId,
      title: title.trim(),
      description: description?.trim(),
      priority: priority,
      status: TaskStatus.todo,
      dueDate: dueDate?.toUtc(),
      tags: tags,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveTask(task);
    await _appendDirectAudit(
      actionType: 'createTask',
      toolName: 'create_task',
      metadata: {'record_id': task.id, 'title': task.title},
    );
    await refresh();
  }

  Future<void> toggleTaskCompletion(NimmyTask task) async {
    final now = _clock().toUtc();
    final isDone = task.status == TaskStatus.done;
    final updated = task.copyWith(
      status: isDone ? TaskStatus.todo : TaskStatus.done,
      completedAt: isDone ? null : now,
      updatedAt: now,
    );
    await _repository.saveTask(updated);
    await _appendDirectAudit(
      actionType: isDone ? 'uncompleteTask' : 'completeTask',
      toolName: 'complete_task',
      metadata: {'record_id': task.id, 'status': updated.status.name},
    );
    await refresh();
  }

  Future<void> updateTask(NimmyTask task) async {
    final now = _clock().toUtc();
    final updated = task.copyWith(updatedAt: now);
    await _repository.saveTask(updated);
    await _appendDirectAudit(
      actionType: 'editTask',
      toolName: 'edit_task',
      metadata: {'record_id': task.id},
    );
    await refresh();
  }

  Future<void> deleteTask(String id) async {
    await _repository.deleteTask(id);
    await _appendDirectAudit(
      actionType: 'deleteTask',
      toolName: 'delete_task',
      metadata: {'record_id': id},
    );
    await refresh();
  }

  // --- Project Operations ---

  Future<void> createProject({
    required String title,
    String? description,
    String color = '#A855F7',
    String? icon,
  }) async {
    final now = _clock().toUtc();
    final project = NimmyProject(
      id: _uuid.v4(),
      userId: _toolRegistry.userId,
      title: title.trim(),
      description: description?.trim(),
      color: color,
      icon: icon,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveProject(project);
    await _appendDirectAudit(
      actionType: 'createProject',
      toolName: 'create_project',
      metadata: {'record_id': project.id, 'title': project.title},
    );
    await refresh();
  }

  Future<void> deleteProject(String id) async {
    await _repository.deleteProject(id);
    await _appendDirectAudit(
      actionType: 'deleteProject',
      toolName: 'delete_project',
      metadata: {'record_id': id},
    );
    await refresh();
  }

  // --- Goal Operations ---

  Future<void> createGoal({
    required String title,
    String? description,
    DateTime? targetDate,
  }) async {
    final now = _clock().toUtc();
    final goal = NimmyGoal(
      id: _uuid.v4(),
      userId: _toolRegistry.userId,
      title: title.trim(),
      description: description?.trim(),
      targetDate: targetDate?.toUtc(),
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveGoal(goal);
    await _appendDirectAudit(
      actionType: 'createGoal',
      toolName: 'create_goal',
      metadata: {'record_id': goal.id, 'title': goal.title},
    );
    await refresh();
  }

  Future<void> updateGoalProgress(NimmyGoal goal, double progress) async {
    final now = _clock().toUtc();
    final clamped = progress.clamp(0.0, 1.0);
    final updated = goal.copyWith(
      progress: clamped,
      status: clamped >= 1.0 ? 'completed' : 'in_progress',
      updatedAt: now,
    );
    await _repository.saveGoal(updated);
    await _appendDirectAudit(
      actionType: 'updateGoalProgress',
      toolName: 'update_goal',
      metadata: {'record_id': goal.id, 'progress': clamped},
    );
    await refresh();
  }

  Future<void> deleteGoal(String id) async {
    await _repository.deleteGoal(id);
    await _appendDirectAudit(
      actionType: 'deleteGoal',
      toolName: 'delete_goal',
      metadata: {'record_id': id},
    );
    await refresh();
  }

  // --- Habit Operations ---

  Future<void> createHabit({
    required String title,
    String frequency = 'daily',
  }) async {
    final now = _clock().toUtc();
    final habit = NimmyHabit(
      id: _uuid.v4(),
      userId: _toolRegistry.userId,
      title: title.trim(),
      frequency: frequency,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveHabit(habit);
    await _appendDirectAudit(
      actionType: 'createHabit',
      toolName: 'create_habit',
      metadata: {'record_id': habit.id, 'title': habit.title},
    );
    await refresh();
  }

  Future<void> toggleHabitToday(NimmyHabit habit) async {
    final now = _clock().toUtc();
    final isDone = habit.isCompletedToday;
    final newStreak = isDone
        ? (habit.streakCount > 0 ? habit.streakCount - 1 : 0)
        : habit.streakCount + 1;
    final best = newStreak > habit.bestStreak ? newStreak : habit.bestStreak;
    final updated = habit.copyWith(
      lastCompletedAt: isDone ? null : now,
      streakCount: newStreak,
      bestStreak: best,
      updatedAt: now,
    );
    await _repository.saveHabit(updated);
    await _appendDirectAudit(
      actionType: isDone ? 'uncompleteHabit' : 'completeHabit',
      toolName: 'complete_habit',
      metadata: {'record_id': habit.id, 'streak': newStreak},
    );
    await refresh();
  }

  Future<void> deleteHabit(String id) async {
    await _repository.deleteHabit(id);
    await _appendDirectAudit(
      actionType: 'deleteHabit',
      toolName: 'delete_habit',
      metadata: {'record_id': id},
    );
    await refresh();
  }

  // --- Memory & Reminder Operations ---

  Future<void> editMemory(NimmyMemory memory, String newContent) async {
    final updated = memory.copyWith(
      content: newContent.trim(),
      updatedAt: _clock().toUtc(),
    );
    await _repository.saveMemory(updated);
    await _appendDirectAudit(
      actionType: 'editMemory',
      toolName: 'edit_memory',
      metadata: {'record_id': memory.id},
    );
    await refresh();
  }

  Future<void> updateMemory(NimmyMemory memory, String newContent) =>
      editMemory(memory, newContent);

  Future<void> deleteMemory(NimmyMemory memory) async {
    await _repository.deleteMemory(memory.id);
    await _appendDirectAudit(
      actionType: 'deleteMemory',
      toolName: 'delete_memory',
      metadata: {'record_id': memory.id},
    );
    await refresh();
  }

  Future<void> deleteReminder(NimmyReminder reminder) async {
    await _toolRegistry.cancelReminderNotification(reminder.id);
    await _repository.deleteReminder(reminder.id);
    await _appendDirectAudit(
      actionType: 'deleteReminder',
      toolName: 'delete_reminder',
      metadata: {'record_id': reminder.id},
    );
    await refresh();
  }

  Future<void> rescheduleReminder(
    NimmyReminder reminder,
    DateTime newScheduledAt, {
    String? reason,
  }) async {
    final now = _clock().toUtc();
    await _toolRegistry.cancelReminderNotification(reminder.id);
    final updated = reminder.copyWith(
      scheduledAt: newScheduledAt.toUtc(),
      updatedAt: now,
    );
    await _repository.saveReminder(updated);
    await _appendDirectAudit(
      actionType: 'rescheduleReminder',
      toolName: 'reschedule_reminder',
      metadata: {
        'record_id': reminder.id,
        'new_scheduled_at': newScheduledAt.toUtc().toIso8601String(),
        if (reason != null) 'reason': reason,
      },
    );
    await refresh();
  }

  // --- Calendar Event Operations ---

  Future<void> createCalendarEvent({
    required String title,
    required DateTime startTime,
    DateTime? endTime,
    bool isAllDay = false,
    EventType eventType = EventType.personal,
    String? description,
    String? location,
    String? colorHex,
    String? taskId,
  }) async {
    final now = _clock().toUtc();
    final event = NimmyCalendarEvent(
      id: _uuid.v4(),
      userId: _toolRegistry.userId,
      taskId: taskId,
      title: title.trim(),
      description: description?.trim(),
      eventType: eventType,
      startTime: startTime.toUtc(),
      endTime: endTime?.toUtc(),
      isAllDay: isAllDay,
      location: location?.trim(),
      colorHex: colorHex,
      createdAt: now,
      updatedAt: now,
    );
    await _repository.saveCalendarEvent(event);
    await _appendDirectAudit(
      actionType: 'createCalendarEvent',
      toolName: 'create_calendar_event',
      metadata: {'record_id': event.id, 'title': event.title},
    );
    await refresh();
  }

  Future<void> updateCalendarEvent(NimmyCalendarEvent event) async {
    final now = _clock().toUtc();
    final updated = event.copyWith(updatedAt: now);
    await _repository.saveCalendarEvent(updated);
    await _appendDirectAudit(
      actionType: 'editCalendarEvent',
      toolName: 'edit_calendar_event',
      metadata: {'record_id': event.id},
    );
    await refresh();
  }

  Future<void> deleteCalendarEvent(String id) async {
    await _repository.deleteCalendarEvent(id);
    await _appendDirectAudit(
      actionType: 'deleteCalendarEvent',
      toolName: 'delete_calendar_event',
      metadata: {'record_id': id},
    );
    await refresh();
  }

  Future<void> rescheduleCalendarEvent(
    String id,
    DateTime newStart, {
    DateTime? newEnd,
    String? reason,
  }) async {
    final existing = await _repository.findCalendarEventById(id);
    if (existing == null) return;
    final now = _clock().toUtc();
    DateTime? finalEnd = newEnd?.toUtc();
    if (finalEnd == null && existing.endTime != null) {
      final duration = existing.endTime!.difference(existing.startTime);
      finalEnd = newStart.toUtc().add(duration);
    }
    final updated = existing.copyWith(
      startTime: newStart.toUtc(),
      endTime: finalEnd,
      updatedAt: now,
    );
    await _repository.saveCalendarEvent(updated);
    await _appendDirectAudit(
      actionType: 'rescheduleCalendarEvent',
      toolName: 'reschedule_calendar_event',
      metadata: {
        'record_id': id,
        'new_start': newStart.toUtc().toIso8601String(),
        if (reason != null) 'reason': reason,
      },
    );
    await refresh();
  }

  void setOrbState(NimmyOrbState value, {String? message}) {
    _orbState = value;
    if (message != null) _assistantMessage = message;
    notifyListeners();
  }

  Future<void> _appendDirectAudit({
    required String actionType,
    required String toolName,
    required Map<String, dynamic> metadata,
  }) {
    final now = _clock().toUtc();
    return _repository.appendAuditEvent(
      AuditEvent(
        id: _uuid.v4(),
        userId: _toolRegistry.userId,
        actionType: actionType,
        toolName: toolName,
        requestId: _uuid.v4(),
        source: InteractionSource.text,
        status: AuditStatus.executed,
        createdAt: now,
        executedAt: now,
        metadata: metadata,
      ),
    );
  }
}
