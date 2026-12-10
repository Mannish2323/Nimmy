import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';
import 'package:nimmy/widgets/confirmation_sheet.dart';
import 'package:nimmy/widgets/glow_button.dart';
import 'package:provider/provider.dart';

class _AllowedPermissions extends PermissionService {
  @override
  Future<NimmyPermissionStatus> request(NimmyPermission permission) async =>
      NimmyPermissionStatus.allowed;
}

class _NoWakeModel implements WakeWordPlatform {
  @override
  Stream<WakeWordEvent> get events => const Stream.empty();
  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();
  @override
  Future<WakeWordOperationResult> start({double threshold = 0.5}) async =>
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

class _FakeVoice implements VoiceGateway {
  TranscriptCallback? transcript;
  VoiceSoundLevelCallback? sound;
  bool listening = false;
  bool failCancel = false;
  int cancelled = 0;
  int stopped = 0;
  int spoken = 0;
  Completer<bool>? speechCompletion;
  Completer<VoiceCaptureStartResult>? startGate;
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
    transcript = onTranscript;
    sound = onSoundLevel;
    final gate = startGate;
    if (gate != null) {
      final result = await gate.future;
      listening = result.started;
      return result;
    }
    listening = true;
    return const VoiceCaptureStartResult(VoiceCaptureStartStatus.started);
  }

  @override
  Future<void> cancelListening() async {
    cancelled++;
    if (failCancel) throw StateError('Test fixture: capture stop failed');
    listening = false;
  }

  @override
  Future<void> stopListening() async {
    stopped++;
    listening = false;
  }

  @override
  Future<bool> speak(String text) {
    spoken++;
    return speechCompletion?.future ?? Future.value(false);
  }

  @override
  Future<bool> stopSpeaking() async {
    if (speechCompletion?.isCompleted == false) {
      speechCompletion!.complete(false);
    }
    return true;
  }

  @override
  Future<void> shutdown() async {
    await cancelListening();
    await stopSpeaking();
  }
}

Future<void> _transition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<({NimmyController controller, _FakeVoice voice, WakeWordService wake})>
_open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = InMemoryNimmyRepository();
  await repository.initialize();
  final controller = NimmyController(
    repository: repository,
    intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
    toolRegistry: ToolRegistry(
      repository: repository,
      reminderScheduler: NoopReminderScheduler(),
    ),
  );
  await controller.initialize();
  final voice = _FakeVoice();
  final wake = WakeWordService(platform: _NoWakeModel());
  addTearDown(controller.dispose);
  addTearDown(wake.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<NimmyController>.value(value: controller),
        Provider<VoiceGateway>.value(value: voice),
        ChangeNotifierProvider<WakeWordService>.value(value: wake),
        Provider<PermissionService>.value(value: _AllowedPermissions()),
      ],
      child: MaterialApp(
        theme: JadugarTheme.magicalTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const Scaffold(
          body: NimmyHydroBubbleOverlay(child: SizedBox.expand()),
        ),
      ),
    ),
  );
  await _transition(tester);
  await tester.tap(find.byKey(const Key('hydro_assistant_bubble')));
  await _transition(tester);
  return (controller: controller, voice: voice, wake: wake);
}

Future<void> _proposeMemory(WidgetTester tester) async {
  await tester.enterText(
    find.byType(TextField),
    'Remember that I prefer jasmine tea',
  );
  await tester.tap(find.byTooltip('Send'));
  await _transition(tester);
  expect(find.byType(ConfirmationSheet), findsOneWidget);
}

void main() {
  testWidgets(
    'actual capture levels reach the orb; cancel rejects a late final transcript',
    (tester) async {
      final env = await _open(tester);
      await tester.tap(find.byTooltip('Speak command'));
      await _transition(tester);
      expect(env.controller.orbState, NimmyOrbState.listening);
      expect(
        tester
            .widgetList<NimmyOrbWidget>(find.byType(NimmyOrbWidget))
            .every((orb) => orb.audioLevel == null),
        isTrue,
      );
      env.voice.sound!(-40);
      env.voice.sound!(-10);
      await tester.pump();
      expect(
        tester
            .widgetList<NimmyOrbWidget>(find.byType(NimmyOrbWidget))
            .where((orb) => orb.audioLevel == 1)
            .length,
        2,
      );
      final lateFinal = env.voice.transcript!;
      await tester.tap(find.byTooltip('Cancel capture'));
      await _transition(tester);
      expect(env.voice.cancelled, greaterThan(0));
      expect(env.voice.stopped, 0);
      lateFinal('Remember that I prefer coffee', true);
      await _transition(tester);
      expect(env.controller.pendingProposal, isNull);
      expect(env.controller.memories, isEmpty);
      expect(find.byType(ConfirmationSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('stale confirmation cannot approve a replacement proposal', (
    tester,
  ) async {
    final env = await _open(tester);
    await _proposeMemory(tester);
    final first = env.controller.pendingProposal!;
    await env.controller.cancelPending(expectedProposal: first);
    await env.controller.submitCommand(
      'Remember that my favourite color is blue',
    );
    final replacement = env.controller.pendingProposal!;
    await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
    await _transition(tester);
    expect(env.controller.memories, isEmpty);
    expect(env.controller.pendingProposal, same(replacement));
    expect(env.voice.spoken, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'failed speech preserves the saved result and never offers mutation retry',
    (tester) async {
      final env = await _open(tester);
      await _proposeMemory(tester);
      await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
      await _transition(tester);
      expect(env.controller.memories, hasLength(1));
      expect(env.voice.spoken, 1);
      expect(env.controller.orbState, NimmyOrbState.error);
      expect(find.byKey(const Key('hydro_voice_warning')), findsOneWidget);
      expect(find.textContaining('Voice reply unavailable'), findsOneWidget);
      expect(find.text('Retry last command'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'closing the sheet releases capture and invalidates its callbacks',
    (tester) async {
      final env = await _open(tester);
      await tester.tap(find.byTooltip('Speak command'));
      await _transition(tester);
      final lateFinal = env.voice.transcript!;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      lateFinal('Remember that I prefer coffee', true);
      await tester.pump();
      expect(env.voice.cancelled, greaterThan(0));
      expect(env.controller.pendingProposal, isNull);
      expect(env.controller.memories, isEmpty);
      final nextOwner = Object();
      expect(await env.wake.acquireAudio(nextOwner), isTrue);
      await env.wake.releaseAudio(nextOwner);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('stopping a voice reply preserves the committed action', (
    tester,
  ) async {
    final env = await _open(tester);
    env.voice.speechCompletion = Completer<bool>();
    await _proposeMemory(tester);
    await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
    await _transition(tester);
    expect(env.controller.memories, hasLength(1));
    expect(env.controller.orbState, NimmyOrbState.speaking);
    await tester.tap(find.text('Stop voice reply'));
    await _transition(tester);
    expect(env.controller.memories, hasLength(1));
    expect(env.controller.pendingProposal, isNull);
    expect(env.controller.orbState, NimmyOrbState.idle);
    expect(env.controller.assistantMessage, contains('Voice stop requested'));
    expect(env.voice.spoken, 1);
    expect(find.byKey(const Key('hydro_voice_warning')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'same-owner interaction revocation rejects late capture before disposal',
    (tester) async {
      final env = await _open(tester);
      await tester.tap(find.byTooltip('Speak command'));
      await _transition(tester);
      final lateFinal = env.voice.transcript!;
      env.controller.cancelActiveInteraction();
      lateFinal('Remember that this must not execute', true);
      await _transition(tester);
      expect(env.controller.pendingProposal, isNull);
      expect(env.controller.memories, isEmpty);
      expect(find.byType(ConfirmationSheet), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(env.voice.cancelled, greaterThan(0));
    },
  );
  testWidgets('editing revokes approval and restores the original command', (
    tester,
  ) async {
    final env = await _open(tester);
    await _proposeMemory(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Edit'));
    await _transition(tester);
    expect(env.controller.pendingProposal, isNull);
    expect(env.controller.memories, isEmpty);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Remember that I prefer jasmine tea',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'typed work cannot release a lease retained after audio cleanup failure',
    (tester) async {
      final env = await _open(tester);
      await tester.tap(find.byTooltip('Speak command'));
      await _transition(tester);
      env.voice.failCancel = true;
      await tester.tap(find.byTooltip('Cancel capture'));
      await _transition(tester);
      expect(
        find.textContaining('Audio cleanup was not confirmed'),
        findsOneWidget,
      );
      final nextOwner = Object();
      expect(await env.wake.acquireAudio(nextOwner), isFalse);
      await _proposeMemory(tester);
      await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
      await _transition(tester);
      expect(env.controller.memories, hasLength(1));
      expect(env.voice.spoken, 0);
      expect(await env.wake.acquireAudio(nextOwner), isFalse);
      env.voice.failCancel = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(await env.wake.acquireAudio(nextOwner), isTrue);
      await env.wake.releaseAudio(nextOwner);
    },
  );
  testWidgets(
    'cancel retains the lease through delayed startup while text stays usable',
    (tester) async {
      final env = await _open(tester);
      final startGate = Completer<VoiceCaptureStartResult>();
      env.voice.startGate = startGate;
      await tester.tap(find.byTooltip('Speak command'));
      await _transition(tester);
      expect(env.voice.listening, isFalse);
      final lateFinal = env.voice.transcript!;
      await tester.tap(find.byTooltip('Cancel capture'));
      await _transition(tester);
      final nextOwner = Object();
      expect(await env.wake.acquireAudio(nextOwner), isFalse);
      expect(find.byTooltip('Stopping audio'), findsOneWidget);
      lateFinal('Remember that this late voice command must not run', true);
      await tester.pump();
      expect(env.controller.pendingProposal, isNull);
      expect(env.controller.memories, isEmpty);
      await _proposeMemory(tester);
      await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
      await _transition(tester);
      expect(env.controller.memories, hasLength(1));
      expect(env.voice.spoken, 0);
      expect(await env.wake.acquireAudio(nextOwner), isFalse);
      startGate.complete(
        const VoiceCaptureStartResult(VoiceCaptureStartStatus.started),
      );
      await _transition(tester);
      expect(env.voice.cancelled, greaterThan(0));
      expect(env.voice.listening, isFalse);
      expect(env.controller.pendingProposal, isNull);
      expect(env.controller.memories, hasLength(1));
      expect(await env.wake.acquireAudio(nextOwner), isTrue);
      await env.wake.releaseAudio(nextOwner);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
