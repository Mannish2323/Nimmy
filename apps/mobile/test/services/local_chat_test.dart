import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/ai/local_chat.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ai.nimmy.nimmy/local_chat');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late NimmyController controller;
  late List<MethodCall> calls;
  late Future<String?> Function() answer;

  setUp(() async {
    final repository = InMemoryNimmyRepository();
    await repository.initialize();
    controller = NimmyController(
      repository: repository,
      intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
      toolRegistry: ToolRegistry(
        repository: repository,
        reminderScheduler: NoopReminderScheduler(),
      ),
      localChat: LocalChat(),
    );
    await controller.initialize();
    calls = [];
    answer = () async => 'A reply';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'answer' ? answer() : null;
    });
  });
  tearDown(() {
    controller.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'only the last adjacent local turn can be used for a follow-up',
    () async {
      await controller.submitCommand('What is gravity?');
      expect(calls.single.arguments, {'question': 'What is gravity?'});
      expect(controller.conversationHistory.last.intent, 'on_device_chat');
      await controller.submitCommand('Explain it more simply');
      expect(calls.last.arguments, {
        'question': 'Explain it more simply',
        'previousQuestion': 'What is gravity?',
        'previousReply': 'A reply',
      });
      await controller.submitCommand('What should I do now?');
      expect(calls, hasLength(2));
      await controller.submitCommand('Write a greeting');
      expect(calls.last.arguments, {'question': 'Write a greeting'});
    },
  );

  test(
    'model text never executes tools and memory still needs approval',
    () async {
      answer = () async => 'Remember that I have a meeting';
      await controller.submitCommand('Write a sample reminder');
      expect(controller.pendingProposal, isNull);
      expect(controller.memories, isEmpty);
      await controller.submitCommand('Remember that my key is private');
      expect(calls, hasLength(1));
      expect(controller.pendingProposal, isNotNull);
      expect(controller.memories, isEmpty);
      await controller.cancelPending();
      await controller.submitCommand('Hi');
      expect(calls.last.arguments, {'question': 'Hi'});
    },
  );

  test(
    'large input and corrupt output fail without a fabricated answer',
    () async {
      await controller.submitCommand('न' * 300);
      expect(calls, isEmpty);
      expect(controller.conversationHistory.last.isError, isTrue);
      answer = () async => ' ';
      await controller.submitCommand('hello');
      expect(controller.conversationHistory.last.isError, isTrue);
      answer = () async => throw PlatformException(code: 'locked');
      await controller.submitCommand('hi');
      expect(controller.conversationHistory.last.isError, isTrue);
      expect(controller.isBusy, isFalse);
    },
  );

  for (final locked in [true, false]) {
    test(
      'late answer cannot cross an interaction boundary (lock = $locked)',
      () async {
        final pending = Completer<String>();
        final started = Completer<void>();
        answer = () {
          started.complete();
          return pending.future;
        };
        final work = controller.submitCommand('Explain optical illusions');
        await started.future;
        if (locked) {
          controller.invalidateOwnerSession();
        } else {
          controller.cancelActiveInteraction();
        }
        pending.complete('late private content');
        await work;
        expect(calls.last.method, 'cancel');
        expect(controller.assistantMessage, isNot(contains('late private')));
        expect(
          controller.conversationHistory.any(
            (t) => t.text.contains('late private'),
          ),
          isFalse,
        );
        if (locked) expect(controller.conversationHistory, isEmpty);
      },
    );
  }
}
