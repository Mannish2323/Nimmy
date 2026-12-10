// Temporary visual-capture harness, deliberately outside the tracked test tree.
// This renders production widgets. It does not test a real Android microphone,
// wake detector, server, or owner unlock, and must not inflate regression totals.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/features/voice/voice_screen.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';
import 'package:provider/provider.dart';

const _voiceBoundary = Key('temporary_actual_voice_capture');
const _orbBoundary = Key('temporary_actual_orb_capture');
const _background = Color(0xFF08151B);

class _DisabledVoice implements VoiceGateway {
  int captureCalls = 0;
  int speechCalls = 0;
  @override
  bool get isListening => false;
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
    captureCalls++;
    throw StateError('Preview must not start microphone capture.');
  }

  @override
  Future<void> cancelListening() async {}
  @override
  Future<void> stopListening() async {}
  @override
  Future<bool> speak(String text) async {
    speechCalls++;
    throw StateError('Preview must not start speech playback.');
  }

  @override
  Future<bool> stopSpeaking() async => true;
  @override
  Future<void> shutdown() async {}
}

class _DisabledPermissions extends PermissionService {
  int requests = 0;
  @override
  Future<NimmyPermissionStatus> request(NimmyPermission permission) async {
    requests++;
    throw StateError('Idle preview must not request permissions.');
  }
}

class _DisabledWake implements WakeWordPlatform {
  @override
  Stream<WakeWordEvent> get events => const Stream.empty();
  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();
  @override
  Future<WakeWordOperationResult> start({double threshold = .5}) async =>
      throw StateError('Preview must not enable wake detection.');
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

Future<void> _loadLocalFonts() async {
  final sdk =
      Platform.environment['NIMMY_FLUTTER_ROOT'] ??
      '/workspace/scratch/b6f25eda1b28/.verification-primary/flutter';
  final directory = '$sdk/bin/cache/artifacts/material_fonts';
  Future<ByteData> font(String filename) async =>
      ByteData.sublistView(await File('$directory/$filename').readAsBytes());
  final roboto = FontLoader('Roboto')
    ..addFont(font('Roboto-Regular.ttf'))
    ..addFont(font('Roboto-Medium.ttf'))
    ..addFont(font('Roboto-Bold.ttf'));
  await roboto.load();
  // The widget-test fallback is normally Ahem rectangles. Use the same locally
  // bundled Roboto face for that fallback so the production text is legible.
  await (FontLoader('Ahem')..addFont(font('Roboto-Regular.ttf'))).load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(font('MaterialIcons-Regular.otf'))).load();
}

Widget _app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF87E9DF),
      brightness: Brightness.dark,
      surface: _background,
    ),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: home,
);

Future<void> _capture(
  WidgetTester tester,
  Key key,
  Directory directory,
  String filename,
) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Flutter returned no PNG bytes.');
      await directory.create(recursive: true);
      final file = File('${directory.path}/$filename');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      debugPrint(
        'ACTUAL_FLUTTER_PREVIEW ${file.path} ${image.width}x${image.height}',
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadLocalFonts);
  testWidgets(
    'temporary capture of production idle voice and droplet widgets',
    (tester) async {
      final output = Directory(
        Platform.environment['NIMMY_PREVIEW_DIR'] ?? '/workspace/scratch/b6f25eda1b28/.verification-primary/actual-flutter-previews',
      );
      tester.view.physicalSize = const Size(860, 1864);
      tester.view.devicePixelRatio = 2;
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
      final voice = _DisabledVoice();
      final permissions = _DisabledPermissions();
      final wake = WakeWordService(platform: _DisabledWake());
      addTearDown(controller.dispose);
      addTearDown(wake.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NimmyController>.value(value: controller),
            Provider<VoiceGateway>.value(value: voice),
            Provider<PermissionService>.value(value: permissions),
            ChangeNotifierProvider<WakeWordService>.value(value: wake),
          ],
          child: _app(
            const RepaintBoundary(key: _voiceBoundary, child: VoiceScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Start listening'), findsOneWidget);
      expect(controller.conversationHistory, isEmpty);
      expect(controller.pendingProposal, isNull);
      expect(voice.captureCalls, 0);
      expect(voice.speechCalls, 0);
      expect(permissions.requests, 0);
      expect(tester.takeException(), isNull);
      await _capture(
        tester,
        _voiceBoundary,
        output,
        'nimmy-voice-idle-actual.png',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      tester.view.physicalSize = const Size(1200, 1200);
      await tester.pumpWidget(
        _app(
          const RepaintBoundary(
            key: _orbBoundary,
            child: ColoredBox(
              color: _background,
              child: Center(child: NimmyOrbWidget(size: 420)),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      await _capture(
        tester,
        _orbBoundary,
        output,
        'nimmy-droplet-idle-actual.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      await tester.runAsync(() async {
        await File('${output.path}/capture-context.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'kind': 'Actual Flutter widget rasterization; not an image-generation mockup',
            'state': 'Idle / tap-to-talk ready',
            'records':
                'Empty local test repository; no synthetic user conversation',
            'audio': 'Disabled fakes; no microphone, wake inference or TTS',
            'network': 'No API client or provider configured',
            'fonts': 'Flutter SDK bundled Roboto and MaterialIcons; Roboto also replaces test fallback Ahem',
            'motion': 'Reduced motion enabled for a deterministic still',
            'device_verification': false,
            'regression_count': 'Visual capture only; exclude this temporary harness from regression totals',
            'files': [
              'nimmy-voice-idle-actual.png',
              'nimmy-droplet-idle-actual.png',
            ],
          }),
        );
      });
    },
  );
}
