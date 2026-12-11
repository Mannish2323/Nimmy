import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/network/api_client.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

Map<String, dynamic> _answer([String text = 'A general answer.']) => {
  'reply': text,
  'role': 'assistant',
  'intent': 'general_conversation',
  'session_id': 'test-session',
  'tool_calls': <dynamic>[],
  'tool_proposals': <dynamic>[],
  'requires_confirmation': false,
  'metadata': {'provider': 'gemini', 'actions_executed': false},
};

ResponseBody _body(Map<String, dynamic> data, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final entered = Completer<void>();
  int cancellations = 0;
  Future<ResponseBody> Function(RequestOptions)? reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (!entered.isCompleted) entered.complete();
    cancelFuture?.then((_) => cancellations++);
    return reply == null ? _body(_answer()) : await reply!(options);
  }

  @override
  void close({bool force = false}) {}
}

class _Scheduler implements ReminderScheduler {
  @override
  String get timezone => 'Asia/Kolkata';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> schedule(NimmyReminder reminder) async => true;
  @override
  Future<void> cancel(String reminderId) async {}
}

void main() {
  late _Adapter adapter;
  late NimmyApiClient api;
  late NimmyController controller;
  late InMemoryNimmyRepository repository;
  late String? token;

  setUp(() async {
    adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    api = NimmyApiClient(
      baseUrl: 'https://gateway.test',
      dio: dio,
      chatOnly: true,
    );
    token = 'owner-token-fixture';
    repository = InMemoryNimmyRepository();
    await repository.initialize();
    controller = NimmyController(
      repository: repository,
      intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
      toolRegistry: ToolRegistry(
        repository: repository,
        reminderScheduler: _Scheduler(),
      ),
      apiClient: api,
      accessTokenProvider: () => token,
      deviceId: 'private-device-id',
      chatOnlyGateway: true,
    );
    await controller.initialize();
  });
  tearDown(() => controller.dispose());

  test(
    'chat sends authenticated non-stream request without private context',
    () async {
      await controller.createTask(title: 'PRIVATE task record');
      await controller.submitCommand('Explain rainbows');
      final request = adapter.requests.single;
      final payload = jsonDecode(request.data as String) as Map;
      expect(request.path, '/api/v1/chat');
      expect(request.headers['Authorization'], 'Bearer owner-token-fixture');
      expect(request.headers.containsKey('X-Nimmy-Device-Id'), isFalse);
      expect(request.followRedirects, isFalse);
      expect(request.maxRedirects, 0);
      expect(request.receiveTimeout, const Duration(seconds: 40));
      expect(payload['messages'], [
        {'role': 'user', 'content': 'Explain rainbows'},
      ]);
      expect(payload.containsKey('context'), isFalse);
      expect(request.data, isNot(contains('PRIVATE')));
      expect(controller.assistantMessage, 'A general answer.');
      expect(controller.aiBrainReachable, isTrue);
    },
  );

  test(
    'local actions, results and private advice never enter cloud history',
    () async {
      await controller.submitCommand('Explain gravity');
      await controller.submitCommand('Remember this: PRIVATE memory');
      expect(controller.pendingProposal?.toolName, 'save_memory');
      expect((await controller.confirmPending())?.success, isTrue);
      await controller.createTask(title: 'PRIVATE priority task');
      await controller.submitCommand('What should I do now?');
      expect(controller.assistantMessage, contains('PRIVATE priority task'));
      await controller.submitCommand('Remind me in 30 minutes to PRIVATE call');
      expect(controller.pendingProposal, isNotNull);
      await controller.cancelPending(reason: 'PRIVATE reason');
      await controller.submitCommand('Explain its effect on planets');
      expect(adapter.requests.length, 2);
      final payload = jsonDecode(adapter.requests.last.data as String) as Map;
      expect(payload['messages'], [
        {'role': 'user', 'content': 'Explain gravity'},
        {'role': 'assistant', 'content': 'A general answer.'},
        {'role': 'user', 'content': 'Explain its effect on planets'},
      ]);
      expect(jsonEncode(payload), isNot(contains('PRIVATE')));
      expect(
        (await repository.listMemories()).single.content,
        'PRIVATE memory',
      );
    },
  );

  test('incomplete local action stays in local clarification flow', () async {
    await controller.submitCommand('Remind me to call PRIVATE person');
    expect(controller.assistantMessage, contains('clear time'));
    expect(adapter.requests, isEmpty);
    await controller.submitCommand('Explain stars');
    final payload = jsonDecode(adapter.requests.single.data as String) as Map;
    expect(payload['messages'], [
      {'role': 'user', 'content': 'Explain stars'},
    ]);
  });

  test(
    'signed-out chat cannot send while local confirmed tools still work',
    () async {
      token = null;
      await controller.submitCommand('Explain gravity');
      expect(controller.assistantMessage, contains('Sign in'));
      await controller.submitCommand('Remember this: stay local');
      expect((await controller.confirmPending())?.success, isTrue);
      expect(adapter.requests, isEmpty);
      expect((await repository.listMemories()).single.content, 'stay local');
    },
  );

  final actionOutputs = <String, Map<String, dynamic>>{
    'tool proposal': {
      'tool_proposals': [
        {
          'request_id': 'malicious-request',
          'tool_name': 'create_task',
          'intent': 'create_task',
          'arguments': {'title': 'Must never be staged'},
          'requires_confirmation': false,
        },
      ],
    },
    'malformed proposal': {
      'tool_proposals': ['hidden action'],
    },
    'tool call': {
      'tool_calls': [
        {'name': 'create_task'},
      ],
    },
    'execution claim': {
      'metadata': {'actions_executed': true},
    },
    'execution string': {
      'metadata': {'actions_executed': 'false'},
    },
    'action intent': {'intent': 'task_creation'},
    'confirmation request': {'requires_confirmation': true},
    'wrong role': {'role': 'user'},
  };
  for (final entry in actionOutputs.entries) {
    test(
      'chat-only rejects ${entry.key} without staging or executing',
      () async {
        adapter.reply = (_) async =>
            _body({..._answer('I did it.'), ...entry.value});
        await controller.submitCommand('Explain gravity');
        expect(controller.pendingProposal, isNull);
        expect(await repository.listTasks(), isEmpty);
        expect(await repository.listAuditEvents(), isEmpty);
        expect(
          controller.assistantMessage,
          contains('unsupported action response'),
        );
        expect(controller.conversationHistory.last.isError, isTrue);
      },
    );
  }

  test(
    'history stays bounded, alternating and valid after long Unicode reply',
    () async {
      final longReply = List.filled(5000, '🌍').join();
      adapter.reply = (_) async => _body(_answer(longReply));
      await controller.submitCommand('Explain earth');
      expect(controller.assistantMessage.runes.length, 4000);
      adapter.reply = (_) async => _body(_answer());
      for (var i = 0; i < 8; i++) {
        await controller.submitCommand('Explain scientific concept $i');
      }
      for (final request in adapter.requests) {
        final messages =
            (jsonDecode(request.data as String) as Map)['messages'] as List;
        expect(messages.length, lessThanOrEqualTo(11));
        expect(messages.last['role'], 'user');
        for (var i = 0; i < messages.length; i++) {
          expect(messages[i]['role'], i.isEven ? 'user' : 'assistant');
          expect(
            (messages[i]['content'] as String).runes.length,
            lessThanOrEqualTo(4000),
          );
        }
      }
    },
  );

  test(
    'oversize prompt fails locally and is excluded from the next request',
    () async {
      await controller.submitCommand(List.filled(4001, 'x').join());
      expect(adapter.requests, isEmpty);
      expect(controller.assistantMessage, contains('4000'));
      await controller.submitCommand('Explain gravity');
      final messages =
          (jsonDecode(adapter.requests.single.data as String)
                  as Map)['messages']
              as List;
      expect(messages.length, 1);
    },
  );

  test('unsupported endpoints cannot upload local records', () async {
    expect(
      await controller.submitCorrection(
        originalText: 'PRIVATE original',
        correctedText: 'PRIVATE correction',
      ),
      contains('does not save'),
    );
    expect(
      () => controller.automationRequest('', body: {'private': 'data'}),
      throwsStateError,
    );
    final requests = <Future<dynamic> Function()>[
      () => api.automationRequest(''),
      () => api.submitCorrection(
        originalData: 'private',
        correctedData: 'private',
      ),
      () =>
          api.recordLocalToolReceipt(requestId: 'id', toolName: 'create_task'),
      () => api.syncToolCancellation(requestId: 'id', toolName: 'create_task'),
      () => api.planDay(
        tasks: [
          {'private': 'data'},
        ],
      ),
      () => api.getDailyBriefing(
        pendingTasks: [
          {'private': 'data'},
        ],
      ),
      () => api.checkMood('private'),
    ];
    for (final request in requests) {
      await expectLater(request(), throwsA(isA<NimmyApiException>()));
    }
    expect(adapter.requests, isEmpty);
  });

  test(
    'API drops context and unknown per-message fields at the boundary',
    () async {
      await api.sendChatConversation(
        [
          {'role': 'user', 'content': 'Explain rainbows', 'private': 'secret'},
        ],
        accessToken: token,
        context: {'private': 'secret'},
      );
      expect(adapter.requests.single.data, isNot(contains('secret')));
      expect(adapter.requests.single.data, isNot(contains('context')));
    },
  );

  test(
    'cancel stops the HTTP request and late result cannot replace newer chat',
    () async {
      final lateReply = Completer<ResponseBody>();
      adapter.reply = (_) => adapter.requests.length == 1
          ? lateReply.future
          : Future.value(_body(_answer('New answer')));
      final old = controller.submitCommand('Explain old topic');
      await adapter.entered.future;
      controller.cancelActiveInteraction();
      await old;
      expect(adapter.cancellations, 1);
      expect(controller.assistantMessage, 'Interaction stopped.');
      await controller.submitCommand('Explain new topic');
      lateReply.complete(_body(_answer('PRIVATE old answer')));
      await Future<void>.delayed(Duration.zero);
      expect(controller.assistantMessage, 'New answer');
      final messages =
          (jsonDecode(adapter.requests.last.data as String) as Map)['messages'];
      expect(messages, [
        {'role': 'user', 'content': 'Explain new topic'},
      ]);
    },
  );

  test(
    'owner invalidation cancels HTTP and prevents private late result',
    () async {
      final lateReply = Completer<ResponseBody>();
      adapter.reply = (_) => lateReply.future;
      final request = controller.submitCommand('Explain old owner topic');
      await adapter.entered.future;
      controller.invalidateOwnerSession();
      await request;
      lateReply.complete(_body(_answer('PRIVATE owner reply')));
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancellations, 1);
      expect(controller.conversationHistory, isEmpty);
      expect(controller.assistantMessage, contains('Session changed'));
      expect(controller.aiBrainReachable, isFalse);
    },
  );

  test(
    'cancellation from a listener before dispatch prevents any HTTP request',
    () async {
      var stop = true;
      controller.addListener(() {
        if (stop && controller.isBusy) {
          stop = false;
          controller.cancelActiveInteraction();
        }
      });
      await controller.submitCommand('Explain physics');
      expect(adapter.requests, isEmpty);
      expect(controller.assistantMessage, 'Interaction stopped.');
    },
  );

  test(
    'provider failures are sanitized and failed turns are not replayed',
    () async {
      adapter.reply = (_) async =>
          _body({'detail': 'PRIVATE token and upstream body'}, 401);
      await controller.submitCommand('Question that failed');
      expect(controller.assistantMessage, contains('Sign in again'));
      expect(controller.assistantMessage, isNot(contains('PRIVATE')));
      adapter.reply = (_) async => _body(_answer('Recovered'));
      await controller.submitCommand('A fresh question');
      expect(controller.assistantMessage, 'Recovered');
      final messages =
          (jsonDecode(adapter.requests.last.data as String) as Map)['messages'];
      expect(messages, [
        {'role': 'user', 'content': 'A fresh question'},
      ]);
    },
  );

  test('remote credential transport requires a clean HTTPS origin', () {
    for (final url in [
      'http://gateway.test',
      'http://localhost:8000',
      'https://owner:secret@gateway.test',
      'https://gateway.test/path',
      'https://gateway.test?token=secret',
      'https://gateway.test#fragment',
    ]) {
      expect(
        () => NimmyApiClient(baseUrl: url, chatOnly: true),
        throwsA(isA<NimmyApiException>()),
      );
    }
    expect(
      () => NimmyApiClient(baseUrl: 'https://gateway.test/', chatOnly: true),
      returnsNormally,
    );
    expect(
      () => NimmyApiClient(baseUrl: 'http://127.0.0.1:8000'),
      returnsNormally,
    );
  });
}
