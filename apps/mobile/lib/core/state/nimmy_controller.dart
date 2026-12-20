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
import '../../services/ai/local_chat.dart';
import '../../services/ai/personal_ai_connection.dart';
import '../../services/storage/nimmy_repository.dart';
import '../../services/tools/tool_registry.dart';
import '../../services/voice/device_voice_commands.dart';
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
    bool chatOnlyGateway = false,
    this.personalAi,
    this.localChat,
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
       _chatOnlyGateway = chatOnlyGateway,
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
  String _sessionId;
  bool _cloudConfigured;
  final bool _chatOnlyGateway;
  final PersonalAiConnection? personalAi;
  final LocalChat? localChat;

  bool get cloudConfigured => _cloudConfigured;

  /// A configured client is not proof of a successful live provider request.
  bool get aiGatewayConfigured => _apiClient != null;
  bool get chatOnlyGateway => _chatOnlyGateway;

  /// Capability only: the full AI Brain must still authorize each request.
  bool get supportsAutomations => aiGatewayConfigured && !_chatOnlyGateway;

  List<NimmyCalendarEvent> _calendarEvents = const [];
  List<NimmyReminder> _reminders = const [];
  List<NimmyMemory> _memories = const [];
  List<NimmyTask> _tasks = const [];
  List<NimmyProject> _projects = const [];
  List<NimmyGoal> _goals = const [];
  List<NimmyHabit> _habits = const [];
  List<AuditEvent> _auditEvents = const [];
  final List<NimmyChatTurn> _conversationHistory = [];
  // Only successful cloud-chat pairs belong here. The UI transcript also
  // contains local actions, private summaries and errors, which must stay local.
  final List<Map<String, dynamic>> _cloudConversation = [];
  DateTime _selectedCalendarDate = DateTime.now();

  NimmyOrbState _orbState = NimmyOrbState.idle;
  ToolProposal? _pendingProposal;
  DateTime? _pendingExpiresAt;
  String _assistantMessage = 'How can I help?';
  String? _warning;
  bool _isBusy = false;
  bool _aiBrainReachable = false;

  int _sessionGeneration = 0;
  int _requestGeneration = 0;
  bool _sessionInvalidated = false;
  bool _disposed = false;
  bool _executing = false;
  int get sessionGeneration => _sessionGeneration;
  int get interactionGeneration => _requestGeneration;
  bool get sessionActive => !_sessionInvalidated && !_disposed;
  bool get isExecuting => _executing;
  bool _current(int request) => sessionActive && request == _requestGeneration;

  void invalidateOwnerSession() {
    personalAi?.cancel();
    localChat?.cancel();
    _apiClient?.cancelActiveChatRequests();
    _sessionGeneration++;
    _requestGeneration++;
    _sessionInvalidated = true;
    _pendingProposal = null;
    _pendingExpiresAt = null;
    _conversationHistory.clear();
    _cloudConversation.clear();
    _calendarEvents = const [];
    _reminders = const [];
    _memories = const [];
    _tasks = const [];
    _projects = const [];
    _goals = const [];
    _habits = const [];
    _auditEvents = const [];
    _warning = null;
    _assistantMessage = 'Session changed. Reopen Nimmy to continue.';
    _orbState = NimmyOrbState.idle;
    _aiBrainReachable = false;
    _isBusy = false;
    _sessionId = 'mobile-${_uuid.v4()}';
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    invalidateOwnerSession();
    super.dispose();
  }

  /// Cancelling queued work cannot undo a repository/OS commit already entered.
  void cancelActiveInteraction({bool notify = true, int? expectedGeneration}) {
    if (!sessionActive ||
        (expectedGeneration != null &&
            expectedGeneration != _requestGeneration)) {
      return;
    }
    personalAi?.cancel();
    localChat?.cancel();
    _apiClient?.cancelActiveChatRequests();
    _requestGeneration++;
    _pendingProposal = null;
    _pendingExpiresAt = null;
    _isBusy = false;
    _orbState = NimmyOrbState.idle;
    _warning = _executing
        ? 'An action was already executing. Check its result after unlocking.'
        : null;
    _assistantMessage = 'Interaction stopped.';
    if (notify) notifyListeners();
  }

  List<NimmyCalendarEvent> get calendarEvents =>
      List.unmodifiable(_calendarEvents);
  DateTime get selectedCalendarDate => _selectedCalendarDate;
  void selectCalendarDate(DateTime date) {
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    final owner = _sessionGeneration;
    final repository = _repository;
    final events = await repository.listCalendarEvents();
    final reminders = await repository.listReminders();
    final memories = await repository.listMemories();
    final tasks = await repository.listTasks();
    final projects = await repository.listProjects();
    final goals = await repository.listGoals();
    final habits = await repository.listHabits();
    final audit = await repository.listAuditEvents();
    if (!sessionActive ||
        owner != _sessionGeneration ||
        !identical(repository, _repository)) {
      return;
    }
    _calendarEvents = events;
    _reminders = reminders;
    _memories = memories;
    _tasks = tasks;
    _projects = projects;
    _goals = goals;
    _habits = habits;
    _auditEvents = audit;
    notifyListeners();
  }

  Future<void> updateRepository({
    required NimmyRepository repository,
    required ToolRegistry toolRegistry,
    required bool cloudConfigured,
  }) async {
    if (!sessionActive) return;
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
    if (!sessionActive) {
      return const IntentParseResult.error('This owner session has ended.');
    }
    if (_isBusy || _executing) {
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
    final request = ++_requestGeneration;
    _isBusy = true;
    try {
      NimmyLogger.info(
        'Command submitted',
        category: LogCategory.voice,
        context: {'source': source.name, 'characterCount': trimmed.length},
      );
      _warning = null;
      _pendingProposal = null;
      _pendingExpiresAt = null;
      _orbState = NimmyOrbState.understanding;
      _assistantMessage = 'Thinking…';
      if (DeviceVoiceCommandRouter.matches(trimmed)) {
        // Recognized phone controls are local-only, including on failure.
        // Do not forward numbers, drafts or queries to a model or its history.
        _appendTurn(role: 'user', text: '[Local phone control]');
        notifyListeners();
        if (!_current(request)) {
          return const IntentParseResult.error('Request cancelled.');
        }
        final outcome = await DeviceVoiceCommandRouter.dispatch(trimmed);
        if (!_current(request)) {
          return const IntentParseResult.error('Request cancelled.');
        }
        _assistantMessage = outcome?.message ?? 'Phone control unavailable.';
        final opened = outcome?.opened == true || outcome?.status == 'answered';
        _orbState = opened ? NimmyOrbState.idle : NimmyOrbState.error;
        _appendTurn(
          role: 'assistant',
          text: _assistantMessage,
          intent: 'local_phone_control',
          isError: !opened,
        );
        notifyListeners();
        return IntentParseResult.error(opened ? '' : _assistantMessage);
      }
      _appendTurn(role: 'user', text: trimmed);
      notifyListeners();
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      // A chat-only gateway cannot mutate device data. Route recognized
      // actions through the local, confirmed tool registry first.
      if (_chatOnlyGateway ||
          (_apiClient?.usesStreaming ?? false) ||
          personalAi != null ||
          localChat != null) {
        final localAction = _intentParser.parse(trimmed, source: source);
        if (localAction.hasProposal) {
          return await _stageProposal(
            localAction.proposal!,
            source: source,
            auditMetadata: auditMetadata,
            customResult: localAction,
            request: request,
          );
        }
        if (localAction.clarification != null) {
          return _proposalClarification(localAction.clarification!);
        }
        final localAdvice = _handleOfflineAdvisory(trimmed);
        if (localAdvice != null) {
          _orbState = NimmyOrbState.idle;
          _assistantMessage = localAdvice;
          _appendTurn(
            role: 'assistant',
            text: localAdvice,
            intent: 'offline_advisory',
          );
          notifyListeners();
          return const IntentParseResult.error('');
        }
      }
      final personal = personalAi;
      if (personal != null) {
        try {
          final reply = await personal.answer(
            trimmed,
            requestCurrent: () => _current(request),
          );
          if (!_current(request)) {
            return const IntentParseResult.error('Request cancelled.');
          }
          if (reply != null) {
            _orbState = NimmyOrbState.idle;
            _assistantMessage = reply;
            _appendTurn(
              role: 'assistant',
              text: reply,
              intent: 'personal_ai_conversation',
            );
            notifyListeners();
            return const IntentParseResult.error('');
          }
        } on PersonalAiException catch (error) {
          if (!_current(request)) {
            return const IntentParseResult.error('Request cancelled.');
          }
          _orbState = NimmyOrbState.error;
          _assistantMessage = error.message;
          _appendTurn(role: 'assistant', text: error.message, isError: true);
          notifyListeners();
          return IntentParseResult.error(error.message);
        }
      }
      if (_apiClient == null && localChat != null) {
        return await _answerLocally(trimmed, request);
      }
      if (_apiClient != null &&
          (!_chatOnlyGateway ||
              (_accessTokenProvider?.call()?.trim().isNotEmpty ?? false))) {
        final aiOutcome = await _trySubmitViaAiBrain(
          trimmed,
          source: source,
          auditMetadata: auditMetadata,
          request: request,
        );
        if (!_current(request)) {
          return const IntentParseResult.error('Request cancelled.');
        }
        if (aiOutcome != null) return aiOutcome;
      }
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      final local = _intentParser.parse(trimmed, source: source);
      if (local.hasProposal) {
        return await _stageProposal(
          local.proposal!,
          source: source,
          auditMetadata: auditMetadata,
          customResult: local,
          request: request,
        );
      }
      final advisory = _handleOfflineAdvisory(trimmed);
      if (advisory != null) {
        _orbState = NimmyOrbState.idle;
        _assistantMessage = advisory;
        _appendTurn(
          role: 'assistant',
          text: advisory,
          intent: 'offline_advisory',
        );
        notifyListeners();
        return const IntentParseResult.error('');
      }
      _orbState = NimmyOrbState.error;
      _assistantMessage = _chatOnlyGateway
          ? (_apiClient == null
                ? 'Cloud AI is not configured in this APK. Local reminders, notes, tasks and memories are available.'
                : (_accessTokenProvider?.call()?.trim().isNotEmpty ?? false)
                ? (_warning ??
                      'Cloud AI could not answer. Try again or use a local command.')
                : 'Sign in to Supabase for cloud AI. Local commands still work.')
          : (local.clarification ??
                _warning ??
                local.error ??
                'I could not understand that request.');
      _appendTurn(
        role: 'assistant',
        text: _assistantMessage,
        isError: local.clarification == null,
      );
      notifyListeners();
      return local;
    } finally {
      if (_current(request)) {
        _isBusy = false;
        notifyListeners();
      }
    }
  }

  Future<IntentParseResult> _answerLocally(String question, int request) async {
    // Only an adjacent, successful local exchange may supply context.
    // Never attach a phone command, tool proposal, saved memory or cloud reply.
    final n = _conversationHistory.length;
    final followUp =
        n >= 3 &&
        _conversationHistory[n - 3].role == 'user' &&
        _conversationHistory[n - 2].intent == 'on_device_chat';
    _assistantMessage = 'Thinking on this phone…';
    notifyListeners();
    if (!_current(request)) {
      return const IntentParseResult.error('Request cancelled.');
    }
    try {
      final answer = await localChat!.answer(
        question,
        previousQuestion: followUp ? _conversationHistory[n - 3].text : null,
        previousReply: followUp ? _conversationHistory[n - 2].text : null,
      );
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      _assistantMessage = answer;
      _orbState = NimmyOrbState.idle;
      _appendTurn(role: 'assistant', text: answer, intent: 'on_device_chat');
      return const IntentParseResult.error('');
    } on LocalChatException catch (error) {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      _assistantMessage = error.message;
      _orbState = NimmyOrbState.error;
      _appendTurn(role: 'assistant', text: error.message, isError: true);
      return IntentParseResult.error(error.message);
    }
  }

  Future<IntentParseResult?> _trySubmitViaAiBrain(
    String text, {
    required InteractionSource source,
    required Map<String, dynamic> auditMetadata,
    required int request,
  }) async {
    final api = _apiClient!;
    final conversationOnly = _chatOnlyGateway || api.usesStreaming;
    final token = _accessTokenProvider?.call();
    if ((conversationOnly || _accessTokenProvider != null) &&
        (token == null || token.trim().isEmpty)) {
      _aiBrainReachable = false;
      _warning = 'Sign in to use cloud AI. Local commands still work.';
      return null;
    }
    void onText(String visibleText) {
      if (!_current(request)) return;
      _assistantMessage = visibleText;
      notifyListeners();
    }

    if (api.usesStreaming) api.onChatText = onText;
    try {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      if (conversationOnly && text.runes.length > 4000) {
        throw const NimmyApiException(
          'Use a cloud message of at most 4000 characters.',
        );
      }
      final historyPayload = conversationOnly
          ? <Map<String, dynamic>>[
              ..._cloudConversation,
              {'role': 'user', 'content': text},
            ]
          : _conversationHistory
                .skip(
                  _conversationHistory.length > 10
                      ? _conversationHistory.length - 10
                      : 0,
                )
                .map((t) => {'role': t.role, 'content': t.text})
                .toList();

      final contextPayload = conversationOnly
          ? null
          : {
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
              'calendar_events': _calendarEvents
                  .take(15)
                  .map(
                    (e) => {
                      'id': e.id,
                      'title': e.title,
                      'start_time': e.startTime.toUtc().toIso8601String(),
                      'end_time': e.endTime?.toUtc().toIso8601String(),
                    },
                  )
                  .toList(),
              'projects': _projects
                  .take(15)
                  .map((p) => {'id': p.id, 'title': p.title})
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

      final response = await api.sendChatConversation(
        historyPayload,
        accessToken: token,
        deviceId: _deviceId,
        sessionId: _sessionId,
        timezone: _timezone,
        source: source.name,
        context: contextPayload,
      );
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      _aiBrainReachable = true;
      if (_chatOnlyGateway && !response.isChatOnlyReply) {
        throw const NimmyApiException(
          'Cloud AI returned an unsupported action response. Nothing was executed.',
        );
      }
      if (response.toolProposals.length > 1) {
        return _proposalClarification(
          'Please choose one action to review first. No actions were executed.',
        );
      }
      if (response.toolProposals.isNotEmpty) {
        final payload = response.toolProposals.first;
        final mapped = _mapAiProposal(
          payload,
          originalText: text,
          source: source,
        );
        return await _stageProposal(
          mapped,
          source: source,
          auditMetadata: auditMetadata,
          assistantPrompt: response.reply,
          expiresAt: payload.expiresAt,
          request: request,
        );
      }
      if (response.clarification != null &&
          response.clarification!.isNotEmpty) {
        return _proposalClarification(response.clarification!);
      }
      final reply = _chatOnlyGateway
          ? String.fromCharCodes(response.reply.trim().runes.take(4000))
          : response.reply;
      if (conversationOnly &&
          response.intent == 'general_conversation' &&
          reply.trim().isNotEmpty) {
        _cloudConversation.addAll([
          {'role': 'user', 'content': text},
          {
            'role': 'assistant',
            'content': String.fromCharCodes(reply.trim().runes.take(4000)),
          },
        ]);
        if (_cloudConversation.length > 10) {
          _cloudConversation.removeRange(0, _cloudConversation.length - 10);
        }
      }
      _orbState = NimmyOrbState.idle;
      _assistantMessage = reply;
      _appendTurn(role: 'assistant', text: reply, intent: response.intent);
      notifyListeners();
      return const IntentParseResult.error('');
    } on FormatException catch (error) {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      return _proposalClarification(error.message);
    } on NimmyApiException catch (error) {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      _aiBrainReachable = false;
      _warning = error.message;
      if (error.partial) {
        // Partial output is never committed to history or retried as an action.
        _orbState = NimmyOrbState.error;
        _assistantMessage = 'Incomplete AI answer. ${error.message}';
        notifyListeners();
        return IntentParseResult.error(_assistantMessage);
      }
      NimmyLogger.warn(
        'AI Brain unavailable; falling back to local cognitive parser',
        category: LogCategory.ai,
      );
      return null;
    } catch (error, stackTrace) {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      _aiBrainReachable = false;
      NimmyLogger.log(
        LogLevel.warn,
        'Unexpected AI Brain error; falling back to local parser',
        category: LogCategory.ai,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } finally {
      if (identical(api.onChatText, onText)) api.onChatText = null;
    }
  }

  Future<IntentParseResult> _stageProposal(
    ToolProposal proposal, {
    required InteractionSource source,
    required Map<String, dynamic> auditMetadata,
    IntentParseResult? customResult,
    String? assistantPrompt,
    DateTime? expiresAt,
    required int request,
  }) async {
    if (!_current(request)) {
      return const IntentParseResult.error('Request cancelled.');
    }
    try {
      await _toolRegistry.audit(
        proposal,
        AuditStatus.proposed,
        metadata: {...auditMetadata, 'input': proposal.input.toJson()},
      );
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      final localExpiry = _clock().toUtc().add(const Duration(minutes: 2));
      final expiry = expiresAt != null && expiresAt.isBefore(localExpiry)
          ? expiresAt
          : localExpiry;
      if (!expiry.isAfter(_clock().toUtc())) {
        return _proposalClarification(
          'That proposal expired. Please request it again. Nothing was executed.',
        );
      }
      _pendingProposal = proposal;
      _pendingExpiresAt = expiry;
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
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      return customResult ?? IntentParseResult.proposal(proposal);
    } catch (error, stackTrace) {
      if (!_current(request)) {
        return const IntentParseResult.error('Request cancelled.');
      }
      NimmyLogger.error(
        'Failed to audit proposal',
        category: LogCategory.tool,
        error: error,
        stackTrace: stackTrace,
      );
      _orbState = NimmyOrbState.error;
      _assistantMessage =
          'I understood you, but I could not prepare the action. Nothing was changed.';
      _appendTurn(role: 'assistant', text: _assistantMessage, isError: true);
      notifyListeners();
      return IntentParseResult.error(_assistantMessage);
    }
  }

  IntentParseResult _proposalClarification(String message) {
    _pendingProposal = null;
    _pendingExpiresAt = null;
    _orbState = NimmyOrbState.idle;
    _assistantMessage = message;
    _appendTurn(role: 'assistant', text: message);
    notifyListeners();
    return IntentParseResult.clarification(message);
  }

  ToolProposal _mapAiProposal(
    AiToolProposalPayload payload, {
    required String originalText,
    required InteractionSource source,
  }) {
    final args = payload.arguments;
    const fields = <String, Set<String>>{
      'create_reminder': {
        'title',
        'scheduled_at',
        'timezone',
        'recurrence',
        'notes',
      },
      'reschedule_reminder': {'id', 'scheduled_at', 'reason'},
      'delete_reminder': {'id'},
      'save_memory': {'content', 'category', 'importance', 'source_reference'},
      'create_task': {
        'title',
        'priority',
        'due_date',
        'timezone',
        'project_id',
        'description',
        'recurrence',
        'tags',
      },
      'edit_task': {
        'task_id',
        'title_query',
        'title',
        'priority',
        'due_date',
        'description',
        'project_id',
        'tags',
      },
      'complete_task': {'task_id', 'title_query', 'completed_at'},
      'delete_task': {'task_id', 'title_query'},
      'reschedule_task': {'task_id', 'title_query', 'new_due_date', 'reason'},
      'create_calendar_event': {
        'title',
        'start_time',
        'end_time',
        'is_all_day',
        'event_type',
        'description',
        'location',
        'color_hex',
        'task_id',
      },
      'edit_calendar_event': {
        'id',
        'title',
        'start_time',
        'end_time',
        'is_all_day',
        'event_type',
        'description',
        'location',
        'color_hex',
      },
      'delete_calendar_event': {'id'},
      'reschedule_calendar_event': {'id', 'start_time', 'end_time', 'reason'},
      'create_note': {'content', 'title'},
      'launch_app': {'app_name', 'package_name'},
    };
    final allowed = fields[payload.toolName];
    if (allowed == null || args.keys.any((key) => !allowed.contains(key))) {
      throw const FormatException(
        'The proposed action has an unsupported name or field. Please review the request.',
      );
    }
    String? text(String key, {bool required = false}) {
      final value = args[key];
      if (value == null && !required) return null;
      if (value is! String || (required && value.trim().isEmpty)) {
        throw FormatException('Please provide a valid $key before confirming.');
      }
      return value.trim();
    }

    DateTime? date(String key, {bool required = false}) {
      final raw = text(key, required: required);
      if (raw == null) return null;
      final value = DateTime.tryParse(raw);
      if (value == null) {
        throw FormatException('Please clarify $key, including date and time.');
      }
      return value.toUtc();
    }

    bool? boolean(String key) {
      final value = args[key];
      if (value == null) return null;
      if (value is! bool) throw FormatException('$key must be true or false.');
      return value;
    }

    List<String>? tags() {
      final value = args['tags'];
      if (value == null) return null;
      if (value is! List || value.any((item) => item is! String)) {
        throw const FormatException('Task tags must be a list of text values.');
      }
      return List<String>.unmodifiable(value.cast<String>());
    }

    T? enumeration<T extends Enum>(String key, List<T> values) {
      final raw = text(key);
      if (raw == null) return null;
      final matches = values.where(
        (value) => value.name.toLowerCase() == raw.toLowerCase(),
      );
      if (matches.isEmpty) {
        throw FormatException('Please choose a supported $key.');
      }
      return matches.single;
    }

    String existingId(String key, Iterable<String> ids, String label) {
      final id = text(key, required: true)!;
      if (!ids.contains(id)) {
        throw FormatException(
          'That $label is not in this owner’s local records. Choose it again.',
        );
      }
      return id;
    }

    String taskId({bool incompleteOnly = false}) {
      final eligible = _tasks.where(
        (task) => !incompleteOnly || !task.isCompleted,
      );
      final id = text('task_id');
      if (id != null && id.isNotEmpty) {
        if (!eligible.any((task) => task.id == id)) {
          throw const FormatException(
            'Choose an existing local task before changing it.',
          );
        }
        return id;
      }
      final query = text('title_query')?.toLowerCase();
      if (query == null || query.isEmpty) {
        throw const FormatException(
          'Which task do you mean? Please choose a task or give its title.',
        );
      }
      final exact = eligible
          .where((task) => task.title.trim().toLowerCase() == query)
          .toList();
      final matches = exact.isEmpty
          ? eligible
                .where((task) => task.title.toLowerCase().contains(query))
                .toList()
          : exact;
      if (matches.length != 1) {
        throw FormatException(
          matches.isEmpty
              ? 'No local task matches that title. Which task do you mean?'
              : 'More than one task matches. Please choose the exact task.',
        );
      }
      return matches.single.id;
    }

    void hasEdits(Set<String> keys) {
      if (!keys.any((key) => args[key] != null)) {
        throw const FormatException('What would you like to change?');
      }
    }

    final ToolInput input;
    final NimmyIntent intent;
    switch (payload.toolName) {
      case 'create_reminder':
        intent = NimmyIntent.createReminder;
        input = CreateReminderInput(
          title: text('title', required: true)!,
          scheduledAt: date('scheduled_at', required: true)!,
          timezone: text('timezone') ?? _timezone,
          recurrence: text('recurrence'),
          notes: text('notes'),
        );
      case 'reschedule_reminder':
        intent = NimmyIntent.rescheduleReminder;
        input = RescheduleReminderInput(
          id: existingId('id', _reminders.map((r) => r.id), 'reminder'),
          scheduledAt: date('scheduled_at', required: true)!,
          reason: text('reason'),
        );
      case 'delete_reminder':
        intent = NimmyIntent.deleteReminder;
        input = DeleteReminderInput(
          id: existingId('id', _reminders.map((r) => r.id), 'reminder'),
        );
      case 'save_memory':
        intent = NimmyIntent.saveMemory;
        final categoryName = text('category') ?? 'note';
        final category = switch (categoryName) {
          'profile' => MemoryCategory.person,
          'knowledge' || 'event' || 'idea' => MemoryCategory.note,
          'correction' => MemoryCategory.other,
          _ =>
            enumeration('category', MemoryCategory.values) ??
                MemoryCategory.note,
        };
        input = SaveMemoryInput(
          content: text('content', required: true)!,
          category: category,
          importance:
              enumeration('importance', MemoryImportance.values) ??
              MemoryImportance.normal,
          sourceReference: text('source_reference'),
        );
      case 'create_task':
        intent = NimmyIntent.createTask;
        input = CreateTaskInput(
          title: text('title', required: true)!,
          priority:
              enumeration('priority', TaskPriority.values) ??
              TaskPriority.medium,
          dueDate: date('due_date'),
          timezone: text('timezone') ?? _timezone,
          projectId: text('project_id'),
          description: text('description'),
          recurrence: text('recurrence'),
          tags: tags() ?? const [],
        );
      case 'edit_task':
        intent = NimmyIntent.editTask;
        hasEdits({
          'title',
          'priority',
          'due_date',
          'description',
          'project_id',
          'tags',
        });
        input = EditTaskInput(
          taskId: taskId(),
          title: args['title'] == null ? null : text('title', required: true)!,
          priority: enumeration('priority', TaskPriority.values),
          dueDate: date('due_date'),
          description: text('description'),
          projectId: text('project_id'),
          tags: tags(),
        );
      case 'complete_task':
        intent = NimmyIntent.completeTask;
        input = CompleteTaskInput(
          taskId: taskId(incompleteOnly: true),
          completedAt: date('completed_at'),
        );
      case 'delete_task':
        intent = NimmyIntent.deleteTask;
        input = DeleteTaskInput(taskId: taskId());
      case 'reschedule_task':
        intent = NimmyIntent.rescheduleTask;
        input = RescheduleTaskInput(
          taskId: taskId(),
          newDueDate: date('new_due_date', required: true)!,
          reason: text('reason'),
        );
      case 'create_calendar_event':
        intent = NimmyIntent.createCalendarEvent;
        input = CreateCalendarEventInput(
          title: text('title', required: true)!,
          startTime: date('start_time', required: true)!,
          endTime: date('end_time'),
          isAllDay: boolean('is_all_day') ?? false,
          eventType:
              enumeration('event_type', EventType.values) ?? EventType.personal,
          description: text('description'),
          location: text('location'),
          colorHex: text('color_hex'),
          taskId: text('task_id'),
        );
      case 'edit_calendar_event':
        intent = NimmyIntent.editCalendarEvent;
        hasEdits({
          'title',
          'start_time',
          'end_time',
          'is_all_day',
          'event_type',
          'description',
          'location',
          'color_hex',
        });
        input = EditCalendarEventInput(
          id: existingId(
            'id',
            _calendarEvents.map((e) => e.id),
            'calendar event',
          ),
          title: args['title'] == null ? null : text('title', required: true)!,
          startTime: date('start_time'),
          endTime: date('end_time'),
          isAllDay: boolean('is_all_day'),
          eventType: enumeration('event_type', EventType.values),
          description: text('description'),
          location: text('location'),
          colorHex: text('color_hex'),
        );
      case 'delete_calendar_event':
        intent = NimmyIntent.deleteCalendarEvent;
        input = DeleteCalendarEventInput(
          id: existingId(
            'id',
            _calendarEvents.map((e) => e.id),
            'calendar event',
          ),
        );
      case 'reschedule_calendar_event':
        intent = NimmyIntent.rescheduleCalendarEvent;
        input = RescheduleCalendarEventInput(
          id: existingId(
            'id',
            _calendarEvents.map((e) => e.id),
            'calendar event',
          ),
          startTime: date('start_time', required: true)!,
          endTime: date('end_time'),
          reason: text('reason'),
        );
      case 'create_note':
        intent = NimmyIntent.createNote;
        input = CreateNoteInput(
          content: text('content', required: true)!,
          title: text('title') ?? '',
        );
      case 'launch_app':
        intent = NimmyIntent.launchApp;
        final package = text('package_name', required: true)!;
        if (!RegExp(
          r'^[a-zA-Z][a-zA-Z0-9_]*(?:\.[a-zA-Z0-9_]+)+$',
        ).hasMatch(package)) {
          throw const FormatException(
            'Please select a valid installed Android app.',
          );
        }
        input = LaunchAppInput(
          appName: text('app_name', required: true)!,
          packageName: package,
        );
      default:
        throw const FormatException(
          'That action is not available in this app. Please choose a supported action.',
        );
    }
    return ToolProposal(
      requestId: payload.requestId.isEmpty ? _uuid.v4() : payload.requestId,
      intent: intent,
      toolName: payload.toolName,
      input: input,
      source: source,
      originalText: originalText,
    );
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
    if (!sessionActive) return 'This owner session has ended.';
    if (_chatOnlyGateway) {
      const message =
          'This AI connection does not save corrections. Edit the local record or send a revised chat message.';
      _assistantMessage = message;
      _appendTurn(role: 'assistant', text: message, intent: 'correction');
      notifyListeners();
      return message;
    }
    final request = _requestGeneration;
    final serverAck = await _apiClient?.submitCorrection(
      originalData: originalText,
      correctedData: correctedText,
      context: category,
      sessionId: _sessionId,
      accessToken: _accessTokenProvider?.call(),
      deviceId: _deviceId,
    );
    if (!_current(request)) {
      return 'Correction response discarded after the session changed.';
    }
    final ack =
        serverAck ??
        'The correction was not saved to the server. Please edit the saved memory directly or retry.';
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
    if (!sessionActive ||
        pending == null ||
        _isBusy ||
        _executing ||
        (expectedProposal != null && !identical(expectedProposal, pending))) {
      return null;
    }
    if (_pendingExpiresAt == null ||
        !_pendingExpiresAt!.isAfter(_clock().toUtc())) {
      await cancelPending(
        reason: 'proposal_expired',
        expectedProposal: pending,
      );
      if (sessionActive) {
        _assistantMessage =
            'That review expired. Request the action again before confirming.';
        notifyListeners();
      }
      return null;
    }
    if (reviewedReminder != null &&
        (expectedProposal == null || pending.input is! CreateReminderInput)) {
      return null;
    }
    final proposal = reviewedReminder == null
        ? pending
        : ToolProposal(
            requestId: pending.requestId,
            intent: pending.intent,
            toolName: pending.toolName,
            input: reviewedReminder,
            source: pending.source,
            originalText: pending.originalText,
          );
    final request = ++_requestGeneration;
    final registry = _toolRegistry;
    final accessToken = _accessTokenProvider?.call();
    _isBusy = true;
    _orbState = NimmyOrbState.executing;
    _assistantMessage = 'Completing that now…';
    _warning = null;
    notifyListeners();
    try {
      await registry.audit(
        proposal,
        AuditStatus.confirmed,
        metadata: auditMetadata,
      );
      if (!_current(request)) return null;
      if (_pendingExpiresAt == null ||
          !_pendingExpiresAt!.isAfter(_clock().toUtc())) {
        await cancelPending(
          reason: 'proposal_expired',
          expectedProposal: pending,
        );
        return null;
      }
      _executing = true;
      final result = await registry.execute(proposal, confirmed: true);
      _executing = false;
      if (!_current(request)) return null;
      var warning = result.warning;
      if (_apiClient != null && !_chatOnlyGateway && result.success) {
        final recorded = await _apiClient.recordLocalToolReceipt(
          requestId: proposal.requestId,
          toolName: proposal.toolName,
          localRecordId: result.recordId,
          wasDuplicate: result.wasDuplicate,
          warning: result.warning,
          source: proposal.source.name,
          accessToken: accessToken,
          deviceId: _deviceId,
        );
        if (!_current(request)) return null;
        if (!recorded) {
          warning = [
            if (warning != null) warning,
            'The local action completed, but the server receipt was not acknowledged.',
          ].join(' ');
        }
      }
      _pendingProposal = null;
      _pendingExpiresAt = null;
      _assistantMessage = result.message;
      _warning = warning;
      _orbState = result.success ? NimmyOrbState.success : NimmyOrbState.error;
      _appendTurn(
        role: 'assistant',
        text: result.message,
        intent: proposal.intent.name,
        toolSummary: result.success
            ? '${proposal.toolName} executed locally'
            : null,
        isError: !result.success,
      );
      await refresh();
      if (!_current(request)) return null;
      return ToolExecutionResult(
        success: result.success,
        message: result.message,
        recordId: result.recordId,
        warning: warning,
        wasDuplicate: result.wasDuplicate,
      );
    } catch (error, stackTrace) {
      if (!_current(request)) return null;
      NimmyLogger.error(
        'Tool execution outcome unavailable',
        category: LogCategory.tool,
        error: error,
        stackTrace: stackTrace,
      );
      _pendingProposal = null;
      _pendingExpiresAt = null;
      _orbState = NimmyOrbState.error;
      _assistantMessage =
          'I could not confirm the action outcome. Check your records before retrying.';
      _appendTurn(role: 'assistant', text: _assistantMessage, isError: true);
      notifyListeners();
      return null;
    } finally {
      _executing = false;
      if (_current(request)) {
        _isBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> cancelPending({
    String? reason,
    ToolProposal? expectedProposal,
    int? expectedGeneration,
    bool notify = true,
  }) async {
    if (!sessionActive ||
        (expectedGeneration != null &&
            expectedGeneration != _requestGeneration)) {
      return;
    }
    final proposal = _pendingProposal;
    if (expectedProposal != null && !identical(expectedProposal, proposal)) {
      return;
    }
    if (_executing) {
      _warning =
          'This action has already started. Its result will show when it finishes.';
      if (notify) notifyListeners();
      return;
    }
    final registry = _toolRegistry;
    final accessToken = _accessTokenProvider?.call();
    personalAi?.cancel();
    localChat?.cancel();
    _apiClient?.cancelActiveChatRequests();
    final request = ++_requestGeneration;
    _pendingProposal = null;
    _pendingExpiresAt = null;
    _isBusy = false;
    _orbState = NimmyOrbState.idle;
    _assistantMessage = 'Cancelled the pending interaction.';
    _appendTurn(role: 'assistant', text: _assistantMessage);
    if (notify) notifyListeners();
    if (proposal == null) return;
    try {
      await registry.audit(
        proposal,
        AuditStatus.cancelled,
        metadata: {if (reason != null) 'reason': reason},
      );
      if (!_current(request)) return;
      if (!_chatOnlyGateway) {
        await _apiClient?.syncToolCancellation(
          requestId: proposal.requestId,
          toolName: proposal.toolName,
          source: proposal.source.name,
          reason: reason,
          accessToken: accessToken,
          deviceId: _deviceId,
        );
      }
    } catch (_) {
      /* Local revocation remains immediate even when audit/network fails. */
    }
    if (notify && _current(request)) await refresh();
  }

  Future<dynamic> automationRequest(String path, {Map<String, dynamic>? body}) {
    if (!sessionActive) throw StateError('This owner session has ended.');
    if (_chatOnlyGateway) {
      throw StateError(
        'This AI connection supports conversation only. Automations need the full AI Brain.',
      );
    }
    final api = _apiClient;
    if (api == null) {
      throw StateError('Connect AI Brain to manage automations.');
    }
    return api.automationRequest(
      path,
      body: body,
      accessToken: _accessTokenProvider?.call(),
      deviceId: _deviceId,
    );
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    final now = _clock().toUtc();
    final isDone = task.status == TaskStatus.done;
    final updated = task.copyWith(
      status: isDone ? TaskStatus.todo : TaskStatus.done,
      completedAt: isDone ? null : now,
      clearCompletedAt: isDone,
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    final now = _clock().toUtc();
    final isDone = habit.isCompletedToday;
    final newStreak = isDone
        ? (habit.streakCount > 0 ? habit.streakCount - 1 : 0)
        : habit.streakCount + 1;
    final best = newStreak > habit.bestStreak ? newStreak : habit.bestStreak;
    final updated = habit.copyWith(
      lastCompletedAt: isDone ? null : now,
      clearLastCompletedAt: isDone,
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    await _repository.deleteMemory(memory.id);
    await _appendDirectAudit(
      actionType: 'deleteMemory',
      toolName: 'delete_memory',
      metadata: {'record_id': memory.id},
    );
    await refresh();
  }

  /// Save approves only this exact typed note, never a shared AI proposal.
  /// Keep the text out of the intent parser so punctuation and note category
  /// are not changed by command interpretation.
  Future<ToolExecutionResult?> saveNote(String content) {
    final text = content.trim();
    if (text.isEmpty) {
      return Future.value(
        const ToolExecutionResult(
          success: false,
          message: 'Write a note before saving.',
        ),
      );
    }
    return _executeDirectFormAction(
      ToolProposal(
        requestId: _uuid.v4(),
        intent: NimmyIntent.createNote,
        toolName: 'create_note',
        input: CreateNoteInput(content: text),
        source: InteractionSource.text,
        originalText: 'Save typed note',
      ),
      approval: 'explicit_note_form',
      failureMessage:
          'The note outcome could not be confirmed. Keep your draft and check your notes before retrying.',
      replacePendingProposal: false,
    );
  }

  Future<ToolExecutionResult?> deleteReminder(NimmyReminder reminder) =>
      _executeDirectFormAction(
        ToolProposal(
          requestId: _uuid.v4(),
          intent: NimmyIntent.deleteReminder,
          toolName: 'delete_reminder',
          input: DeleteReminderInput(id: reminder.id),
          source: InteractionSource.text,
          originalText: 'Delete selected reminder',
        ),
      );
  Future<ToolExecutionResult?> rescheduleReminder(
    NimmyReminder reminder,
    DateTime newScheduledAt, {
    String? reason,
  }) => _executeDirectFormAction(
    ToolProposal(
      requestId: _uuid.v4(),
      intent: NimmyIntent.rescheduleReminder,
      toolName: 'reschedule_reminder',
      input: RescheduleReminderInput(
        id: reminder.id,
        scheduledAt: newScheduledAt.toUtc(),
        reason: reason,
      ),
      source: InteractionSource.text,
      originalText: 'Reschedule selected reminder',
    ),
  );

  /// An explicit form or delete dialog approves these exact arguments.
  Future<ToolExecutionResult?> _executeDirectFormAction(
    ToolProposal proposal, {
    String approval = 'explicit_reminder_form',
    String failureMessage =
        'The reminder outcome could not be confirmed. Check its record and alarm before retrying.',
    bool replacePendingProposal = true,
  }) async {
    if (!sessionActive) return null;
    if (_isBusy ||
        _executing ||
        (!replacePendingProposal && _pendingProposal != null)) {
      return const ToolExecutionResult(
        success: false,
        message: 'Finish or cancel the current interaction first.',
      );
    }
    final request = ++_requestGeneration;
    final registry = _toolRegistry;
    _pendingProposal = null;
    _pendingExpiresAt = null;
    _isBusy = true;
    _warning = null;
    notifyListeners();
    try {
      await registry.audit(
        proposal,
        AuditStatus.confirmed,
        metadata: {'approval': approval},
      );
      if (!_current(request)) return null;
      _executing = true;
      final result = await registry.execute(proposal, confirmed: true);
      _executing = false;
      if (!_current(request)) return null;
      _assistantMessage = result.message;
      _warning = result.warning;
      _orbState = result.success ? NimmyOrbState.success : NimmyOrbState.error;
      await refresh();
      return _current(request) ? result : null;
    } catch (_) {
      if (!_current(request)) return null;
      final result = ToolExecutionResult(
        success: false,
        message: failureMessage,
      );
      _assistantMessage = result.message;
      _orbState = NimmyOrbState.error;
      return result;
    } finally {
      _executing = false;
      if (_current(request)) {
        _isBusy = false;
        notifyListeners();
      }
    }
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    final existing = await _repository.findCalendarEventById(id);
    if (!sessionActive) return;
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
    if (!sessionActive) return;
    _orbState = value;
    if (message != null) _assistantMessage = message;
    notifyListeners();
  }

  Future<void> _appendDirectAudit({
    required String actionType,
    required String toolName,
    required Map<String, dynamic> metadata,
  }) {
    if (!sessionActive) return Future<void>.value();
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
