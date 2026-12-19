import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/features/voice/voice_approval_control.dart';
import 'package:nimmy/features/voice/voice_screen.dart';
import 'package:nimmy/models/calendar_event.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/ai/local_chat.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_approval_session.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';
import 'package:nimmy/widgets/confirmation_sheet.dart';
import 'package:nimmy/widgets/glow_button.dart';
import 'package:nimmy/widgets/reminder_review.dart';
import 'package:provider/provider.dart';

class _Permissions extends PermissionService {
  bool fail = false;
  Completer<NimmyPermissionStatus>? gate;
  @override
  Future<NimmyPermissionStatus> request(NimmyPermission permission) async {
    if (fail) throw StateError('Permission service failed');
    return gate?.future ?? NimmyPermissionStatus.allowed;
  }
}

class _WakePlatform implements WakeWordPlatform {
  @override
  Stream<WakeWordEvent> get events => const Stream.empty();
  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();
  @override
  Future<WakeWordOperationResult> start({double threshold = .5}) async =>
      const WakeWordOperationResult(success: false);
  @override
  Future<WakeWordOperationResult> stop() async =>
      const WakeWordOperationResult(success: true, audioReleased: true);
  @override
  Future<WakeWordOperationResult> pause({required String reason}) async =>
      const WakeWordOperationResult(success: true, audioReleased: true);
  @override
  Future<WakeWordOperationResult> resume() async =>
      const WakeWordOperationResult(success: false);
}

class _DelayedWake extends WakeWordService {
  _DelayedWake() : super(platform: _WakePlatform());
  final requested = Completer<void>();
  final handoff = Completer<void>();
  @override
  Future<bool> acquireAudio(Object owner) async {
    if (!requested.isCompleted) requested.complete();
    await handoff.future;
    return super.acquireAudio(owner);
  }
}

class _Voice implements VoiceGateway {
  TranscriptCallback? transcript;
  VoiceSoundLevelCallback? sound;
  bool listening = false;
  bool cancelThrows = false;
  bool stopResult = true;
  int starts = 0;
  int cancelled = 0;
  int spoken = 0;
  int stopCalls = 0;
  Completer<void>? cancelGate;
  Completer<VoiceCaptureStartResult>? startGate;
  Completer<bool>? speechCompletion;
  @override
  bool get isListening => listening;
  @override
  Future<VoiceCaptureStartResult> startCommandCapture({
    required TranscriptCallback onTranscript,
    required VoiceCaptureErrorCallback onError,
    required VoiceCaptureStatusCallback onStatus,
    VoiceSoundLevelCallback? onSoundLevel,
    bool onDevice = false,
    Duration listenFor = const Duration(seconds: 15),
    Duration pauseFor = const Duration(seconds: 2),
  }) async {
    starts++;
    transcript = onTranscript;
    sound = onSoundLevel;
    final result =
        await (startGate?.future ??
            Future.value(
              const VoiceCaptureStartResult(VoiceCaptureStartStatus.started),
            ));
    listening = result.started;
    return result;
  }

  @override
  Future<void> cancelListening() async {
    cancelled++;
    if (cancelThrows) throw StateError('Stop unconfirmed');
    await cancelGate?.future;
    listening = false;
  }

  @override
  Future<void> stopListening() async {
    listening = false;
  }

  @override
  Future<bool> speak(String text) {
    spoken++;
    return speechCompletion?.future ?? Future.value(false);
  }

  @override
  Future<bool> stopSpeaking() async {
    stopCalls++;
    if (stopResult && speechCompletion?.isCompleted == false) {
      speechCompletion!.complete(false);
    }
    return stopResult;
  }

  @override
  Future<void> shutdown() async {
    await cancelListening();
    await stopSpeaking();
  }
}

class _Environment {
  _Environment(
    this.controller,
    this.repository,
    this.voice,
    this.wake,
    this.permissions,
    this.decisions,
  );
  final NimmyController controller;
  final InMemoryNimmyRepository repository;
  final _Voice voice;
  final WakeWordService wake;
  final _Permissions permissions;
  final List<SpokenApprovalDecision> decisions;
}

Future<void> _flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
}

Future<void> _transition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<_Environment> _open(
  WidgetTester tester, {
  bool fullScreen = false,
  VoiceLaunchRequest? launch,
  String? compose,
  LocalChat? localChat,
  WakeWordService? wakeOverride,
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = InMemoryNimmyRepository();
  await repository.initialize();
  final controller = NimmyController(
    repository: repository,
    localChat: localChat,
    intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
    toolRegistry: ToolRegistry(
      repository: repository,
      reminderScheduler: NoopReminderScheduler(),
    ),
  );
  await controller.initialize();
  if (!fullScreen) {
    await controller.submitCommand('Remember that I prefer short replies');
  }
  final voice = _Voice();
  final wake = wakeOverride ?? WakeWordService(platform: _WakePlatform());
  final permissions = _Permissions();
  final decisions = <SpokenApprovalDecision>[];
  addTearDown(controller.dispose);
  addTearDown(wake.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<NimmyController>.value(value: controller),
        Provider<VoiceGateway>.value(value: voice),
        ChangeNotifierProvider<WakeWordService>.value(value: wake),
        Provider<PermissionService>.value(value: permissions),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: fullScreen
            ? VoiceScreen(launchRequest: launch, compose: compose)
            : Scaffold(
                body: VoiceApprovalControl(
                  proposal: controller.pendingProposal!,
                  voice: voice,
                  onDecision: decisions.add,
                ),
              ),
      ),
    ),
  );
  await _flush(tester);
  return _Environment(
    controller,
    repository,
    voice,
    wake,
    permissions,
    decisions,
  );
}

Future<void> _typedMemory(WidgetTester tester, String preference) async {
  await tester.enterText(
    find.byType(TextField).first,
    'Remember that I prefer $preference',
  );
  await tester.tap(find.byTooltip('Send'));
  await _transition(tester);
  await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
  await _transition(tester);
}

void main() {
  testWidgets('a Talk launch captures once and speaks the final local answer', (
    tester,
  ) async {
    const channel = MethodChannel('ai.nimmy.nimmy/local_chat');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final requests = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return 'Cloud droplets join and fall.';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final request = VoiceLaunchRequest();
    final env = await _open(
      tester,
      fullScreen: true,
      launch: request,
      localChat: LocalChat(),
    );
    env.voice.speechCompletion = Completer<bool>()..complete(true);
    expect(env.voice.starts, 1);
    expect(request.consume(), isFalse);
    env.voice.transcript!('How does', false);
    await _flush(tester);
    expect(requests, isEmpty);
    env.voice.transcript!('How does rain form?', true);
    await _transition(tester);
    expect(requests, hasLength(1), reason: env.controller.assistantMessage);
    expect(requests.single.method, 'answer');
    expect(requests.single.arguments['question'], 'How does rain form?');
    expect(env.voice.spoken, 1);
    expect(env.controller.assistantMessage, 'Cloud droplets join and fall.');
    expect(env.controller.pendingProposal, isNull);
  });

  testWidgets('typing opens a composer without starting a microphone', (
    tester,
  ) async {
    final env = await _open(tester, fullScreen: true, compose: 'text');
    expect(find.byType(TextField), findsOneWidget);
    expect(env.voice.starts, 0);
    expect(env.voice.spoken, 0);
  });

  testWidgets(
    'approval microphone is explicit and accepts one bound final yes',
    (tester) async {
      final env = await _open(tester);
      expect(env.voice.starts, 0);
      await tester.tap(find.text('Speak yes / no'));
      await _flush(tester);
      env.voice.transcript!('haan', true);
      env.voice.transcript!('haan', true);
      await _flush(tester);
      expect(env.decisions, [SpokenApprovalDecision.confirm]);
      expect(await env.repository.listMemories(), isEmpty);
    },
  );
  testWidgets('new proposal during pending cleanup revokes old yes', (
    tester,
  ) async {
    final env = await _open(tester);
    env.voice.cancelGate = Completer<void>();
    await tester.tap(find.text('Speak yes / no'));
    await _flush(tester);
    env.voice.transcript!('yes', true);
    await _flush(tester);
    expect(find.text('Stopping microphone…'), findsOneWidget);
    env.controller.cancelActiveInteraction();
    await env.controller.submitCommand('Remember that I prefer tea');
    env.voice.cancelGate!.complete();
    await _flush(tester);
    expect(env.decisions, isEmpty);
  });
  testWidgets('owner change while cleanup waits revokes approval', (
    tester,
  ) async {
    final env = await _open(tester);
    env.voice.cancelGate = Completer<void>();
    await tester.tap(find.text('Speak yes / no'));
    await _flush(tester);
    env.voice.transcript!('yes', true);
    await _flush(tester);
    env.controller.invalidateOwnerSession();
    env.voice.cancelGate!.complete();
    await _flush(tester);
    expect(env.decisions, isEmpty);
  });
  testWidgets(
    'startup timeout retains lease until late start is actually cancelled',
    (tester) async {
      final env = await _open(tester);
      env.voice.startGate = Completer<VoiceCaptureStartResult>();
      await tester.tap(find.text('Speak yes / no'));
      await _flush(tester);
      await tester.pump(const Duration(seconds: 11));
      expect(find.textContaining('startup timed out'), findsOneWidget);
      expect(find.text('Stopping microphone…'), findsOneWidget);
      final competitor = Object();
      expect(await env.wake.acquireAudio(competitor), isFalse);
      env.voice.transcript!('yes', true);
      expect(env.decisions, isEmpty);
      env.voice.startGate!.complete(
        const VoiceCaptureStartResult(VoiceCaptureStartStatus.started),
      );
      await _flush(tester);
      expect(env.voice.cancelled, 1);
      expect(await env.wake.acquireAudio(competitor), isTrue);
      await env.wake.releaseAudio(competitor, resumeWake: false);
    },
  );
  testWidgets('permission failure leaves review buttons available', (
    tester,
  ) async {
    final env = await _open(tester);
    env.permissions.fail = true;
    await tester.tap(find.text('Speak yes / no'));
    await _flush(tester);
    expect(env.voice.starts, 0);
    expect(find.textContaining('Microphone access failed'), findsOneWidget);
    expect(find.text('Speak yes / no'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'full voice uses shared measured orb and ignores cancelled transcript',
    (tester) async {
      final env = await _open(tester, fullScreen: true);
      expect(
        tester.widget<NimmyOrbWidget>(find.byType(NimmyOrbWidget)).audioLevel,
        isNull,
      );
      expect(
        Theme.of(
          tester.element(find.byType(NimmyOrbWidget)),
        ).scaffoldBackgroundColor,
        const Color(0xFF101016),
      );
      await tester.tap(find.text('Start listening'));
      await _flush(tester);
      env.voice.sound!(-50);
      env.voice.sound!(-20);
      await _flush(tester);
      expect(
        tester.widget<NimmyOrbWidget>(find.byType(NimmyOrbWidget)).audioLevel,
        1,
      );
      await tester.tap(find.text('Cancel capture'));
      await _flush(tester);
      env.voice.transcript!('Remember that I prefer tea', true);
      await _flush(tester);
      expect(env.controller.pendingProposal, isNull);
      expect(await env.repository.listMemories(), isEmpty);
      expect(
        tester.widget<NimmyOrbWidget>(find.byType(NimmyOrbWidget)).audioLevel,
        isNull,
      );
    },
  );
  testWidgets(
    'revoked proposal cannot start capture after permission resolves',
    (tester) async {
      final env = await _open(tester);
      env.permissions.gate = Completer<NimmyPermissionStatus>();
      await tester.tap(find.text('Speak yes / no'));
      await _flush(tester);
      env.controller.cancelActiveInteraction();
      env.permissions.gate!.complete(NimmyPermissionStatus.allowed);
      await _flush(tester);
      expect(env.voice.starts, 0);
      expect(env.decisions, isEmpty);
    },
  );
  testWidgets(
    'same owner cancellation invalidates full-screen permission request',
    (tester) async {
      final env = await _open(tester, fullScreen: true);
      env.permissions.gate = Completer<NimmyPermissionStatus>();
      await tester.tap(find.text('Start listening'));
      await _flush(tester);
      env.controller.cancelActiveInteraction();
      env.permissions.gate!.complete(NimmyPermissionStatus.allowed);
      await _flush(tester);
      expect(env.voice.starts, 0);
    },
  );
  testWidgets('event review displays every consequential edit', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final start = DateTime.utc(2026, 12, 11, 10);
    final end = start.add(const Duration(hours: 1));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfirmationSheet(
            proposal: ToolProposal(
              requestId: 'event',
              intent: NimmyIntent.editCalendarEvent,
              toolName: 'edit_calendar_event',
              input: EditCalendarEventInput(
                id: 'event-1',
                title: 'Review meeting',
                startTime: start,
                endTime: end,
                isAllDay: false,
                eventType: EventType.meeting,
                description: 'Agenda details',
                location: 'Office',
                colorHex: '#112233',
              ),
              source: InteractionSource.text,
              originalText: 'Edit meeting',
            ),
          ),
        ),
      ),
    );
    for (final value in [
      'event-1',
      'Review meeting',
      'Nimmy internal calendar',
      'Start',
      'End',
      'No',
      'meeting',
      'Agenda details',
      'Office',
      '#112233',
    ]) {
      expect(find.text(value), findsOneWidget);
    }
  });
  testWidgets('unconfirmed capture stop retains lease and retry releases it', (
    tester,
  ) async {
    final env = await _open(tester);
    env.voice.cancelThrows = true;
    await tester.tap(find.text('Speak yes / no'));
    await _flush(tester);
    env.voice.transcript!('yes', true);
    await _flush(tester);
    expect(env.decisions, isEmpty);
    expect(find.textContaining('stop was not confirmed'), findsOneWidget);
    final competitor = Object();
    expect(await env.wake.acquireAudio(competitor), isFalse);
    env.voice.cancelThrows = false;
    await tester.tap(find.text('Cancel voice approval'));
    await _flush(tester);
    expect(await env.wake.acquireAudio(competitor), isTrue);
    await env.wake.releaseAudio(competitor, resumeWake: false);
  });
  testWidgets(
    'failed speech stop keeps original lease across second typed action and retry',
    (tester) async {
      final env = await _open(tester, fullScreen: true);
      env.voice.speechCompletion = Completer<bool>();
      env.voice.stopResult = false;
      await tester.tap(find.text('Type instead'));
      await _flush(tester);
      await _typedMemory(tester, 'tea');
      expect(env.voice.spoken, 1);
      expect((await env.repository.listMemories()).length, 1);
      await tester.tap(find.text('Stop current interaction'));
      await _flush(tester);
      expect(
        find.textContaining('Voice stop was not confirmed'),
        findsOneWidget,
      );
      expect(env.voice.stopCalls, 1);
      final competitor = Object();
      expect(await env.wake.acquireAudio(competitor), isFalse);
      await _typedMemory(tester, 'coffee');
      expect((await env.repository.listMemories()).length, 2);
      expect(env.voice.spoken, 1);
      expect(await env.wake.acquireAudio(competitor), isFalse);
      env.voice.stopResult = true;
      await tester.tap(find.text('Stop current interaction'));
      await _flush(tester);
      expect(env.voice.stopCalls, 2);
      expect(await env.wake.acquireAudio(competitor), isTrue);
      await env.wake.releaseAudio(competitor, resumeWake: false);
      expect((await env.repository.listMemories()).length, 2);
    },
  );
  testWidgets(
    'opening date picker synchronously revokes bound voice approval',
    (tester) async {
      final env = await _open(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final input = CreateReminderInput(
        title: 'Tea',
        scheduledAt: DateTime.now().add(const Duration(days: 1)),
        timezone: 'Asia/Kolkata',
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ReminderReview(
              input: input,
              voiceApprovalBuilder: (context, reviewed, current) =>
                  VoiceApprovalControl(
                    proposal: env.controller.pendingProposal!,
                    voice: env.voice,
                    reviewIsCurrent: current,
                    onDecision: env.decisions.add,
                  ),
            ),
          ),
        ),
      );
      await _transition(tester);
      await tester.tap(find.text('Speak yes / no').last);
      await _flush(tester);
      final oldTranscript = env.voice.transcript!;
      await tester.tap(find.text('Date'));
      oldTranscript('yes', true);
      await _transition(tester);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(env.decisions, isEmpty);
      expect(tester.takeException(), isNull);
      navigator.pop();
      await _transition(tester);
      navigator.pop();
      await _transition(tester);
    },
  );
  testWidgets(
    'same-owner lock during audio handoff prevents stale private speech',
    (tester) async {
      final wake = _DelayedWake();
      final env = await _open(tester, fullScreen: true, wakeOverride: wake);
      await tester.tap(find.text('Type instead'));
      await _flush(tester);
      await _typedMemory(tester, 'tea');
      expect(wake.requested.isCompleted, isTrue);
      env.controller.cancelActiveInteraction();
      wake.handoff.complete();
      await _flush(tester);
      expect(env.voice.spoken, 0);
      expect((await env.repository.listMemories()).length, 1);
    },
  );
}
