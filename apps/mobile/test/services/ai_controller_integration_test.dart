import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/network/api_client.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/models/memory.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

class _StubScheduler implements ReminderScheduler {
  @override
  String get timezone => 'Asia/Kolkata';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> schedule(NimmyReminder reminder) async => true;

  @override
  Future<void> cancel(String reminderId) async {}
}

class _FakeApiClient extends NimmyApiClient {
  _FakeApiClient(this.handler) : super(baseUrl: 'http://localhost:8000');

  final Future<AiChatResponse> Function(List<Map<String, dynamic>> messages)
  handler;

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
  }) async => true;

  @override
  Future<AiChatResponse> sendChatConversation(
    List<Map<String, dynamic>> messages, {
    String? accessToken,
    String? deviceId,
    String sessionId = 'mobile-session',
    String timezone = 'Asia/Kolkata',
    String source = 'text',
    Map<String, dynamic>? context,
  }) {
    return handler(messages);
  }
}

void main() {
  late InMemoryNimmyRepository repository;
  late ToolRegistry registry;

  setUp(() async {
    repository = InMemoryNimmyRepository();
    await repository.initialize();
    registry = ToolRegistry(
      repository: repository,
      reminderScheduler: _StubScheduler(),
    );
  });

  test(
    'NimmyController stages AI Brain tool proposal and requires confirmation',
    () async {
      final futureIso = DateTime.now()
          .toUtc()
          .add(const Duration(hours: 2))
          .toIso8601String();
      final fakeClient = _FakeApiClient((_) async {
        return AiChatResponse(
          reply: 'I prepared a reminder for you. Please confirm.',
          intent: 'reminder_creation',
          requiresConfirmation: true,
          sessionId: 'sess-1',
          toolProposals: [
            AiToolProposalPayload(
              requestId: 'req-ai-1',
              toolName: 'create_reminder',
              intent: 'reminder_creation',
              arguments: {'title': 'Drink water', 'scheduled_at': futureIso},
              requiresConfirmation: true,
              summary: 'Remind Drink water',
            ),
          ],
        );
      });

      final controller = NimmyController(
        repository: repository,
        intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
        toolRegistry: registry,
        apiClient: fakeClient,
      );
      await controller.initialize();

      await controller.submitCommand('Paani peene ka reminder lagao');
      expect(controller.pendingProposal, isNotNull);
      expect(controller.pendingProposal!.toolName, 'create_reminder');
      expect((await repository.listReminders()).isEmpty, isTrue);

      final pending = controller.pendingProposal!;
      final revised = CreateReminderInput(
        title: 'Refill bottle',
        scheduledAt: DateTime.parse(futureIso).add(const Duration(minutes: 15)),
        timezone: 'Asia/Kolkata',
      );
      final exec = await controller.confirmPending(
        expectedProposal: pending,
        reviewedReminder: revised,
      );
      expect(exec?.success, isTrue);
      final saved = (await repository.listReminders()).single;
      expect(saved.title, revised.title);
      expect(saved.scheduledAt.isAtSameMomentAs(revised.scheduledAt), isTrue);
    },
  );

  test(
    'NimmyController falls back to Hinglish local parser when AI Brain throws',
    () async {
      final failingClient = _FakeApiClient((_) async {
        throw const NimmyApiException('Offline');
      });

      final controller = NimmyController(
        repository: repository,
        intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
        toolRegistry: registry,
        apiClient: failingClient,
      );
      await controller.initialize();

      await controller.submitCommand('Yaad rakhna: I prefer concise summaries');
      expect(controller.aiBrainReachable, isFalse);
      expect(controller.pendingProposal?.toolName, 'save_memory');

      final exec = await controller.confirmPending();
      expect(exec?.success, isTrue);
      final memories = await repository.listMemories();
      expect(memories.length, 1);
      expect(memories.first.category, MemoryCategory.preference);
    },
  );

  test('ToolRegistry executes CreateNoteInput after confirmation', () async {
    const proposal = ToolProposal(
      requestId: 'note-req-1',
      intent: NimmyIntent.createNote,
      toolName: 'create_note',
      input: CreateNoteInput(title: 'Idea', content: 'Build voice shortcuts'),
      source: InteractionSource.text,
      originalText: 'note karo Idea',
    );

    final unconfirmed = await registry.execute(proposal, confirmed: false);
    expect(unconfirmed.success, isFalse);

    final confirmed = await registry.execute(proposal, confirmed: true);
    expect(confirmed.success, isTrue);
    final memories = await repository.listMemories();
    expect(memories.first.category, MemoryCategory.note);
    expect(memories.first.content, contains('Build voice shortcuts'));
  });
}
