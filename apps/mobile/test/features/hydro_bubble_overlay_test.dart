import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/nimmy_orb/hydro_bubble_physics.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/widgets/confirmation_sheet.dart';
import 'package:nimmy/widgets/glow_button.dart';
import 'package:provider/provider.dart';

Future<NimmyController> _createController() async {
  final repository = InMemoryNimmyRepository();
  await repository.initialize();
  final registry = ToolRegistry(
    repository: repository,
    reminderScheduler: NoopReminderScheduler(),
  );
  final controller = NimmyController(
    repository: repository,
    intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
    toolRegistry: registry,
  );
  await controller.initialize();
  return controller;
}

Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  // The bubble distinguishes tap from double-tap before starting its sheet
  // animation. Advance both finite phases; the idle orb itself never settles.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Widget _reduceMotion(BuildContext context, Widget? child) => MediaQuery(
  data: MediaQuery.of(context).copyWith(disableAnimations: true),
  child: child!,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('ai.nimmy.nimmy/bridge');
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, (
      call,
    ) async {
      if (call.method == 'speak' ||
          call.method == 'canDrawOverlays' ||
          call.method == 'isFloatingBubbleRunning') {
        return false; // Native speech/overlays are unavailable in this host fixture.
      }
      throw MissingPluginException('Unexpected bridge method: ${call.method}');
    });
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, null);
  });
  group('Hydro Bubble Physics', () {
    test('clampHydroBubblePosition keeps bubble inside viewport bounds', () {
      const bounds = HydroViewportBounds(
        size: Size(400, 800),
        margin: 16,
        topInset: 24,
        bottomInset: 100,
      );

      expect(
        clampHydroBubblePosition(const Offset(-20, -10), 74, bounds),
        const Offset(16, 24),
      );
      expect(
        clampHydroBubblePosition(const Offset(500, 900), 74, bounds),
        const Offset(400 - 74 - 16, 800 - 74 - 100),
      );
    });

    test('snapHydroBubbleToEdge snaps horizontally to closer screen edge', () {
      const bounds = HydroViewportBounds(
        size: Size(400, 800),
        margin: 16,
        topInset: 16,
        bottomInset: 100,
      );

      final leftSnap = snapHydroBubbleToEdge(const Offset(90, 240), 74, bounds);
      expect(leftSnap.dx, 16);

      final rightSnap = snapHydroBubbleToEdge(
        const Offset(270, 240),
        74,
        bounds,
      );
      expect(rightSnap.dx, 400 - 74 - 16);
    });

    test('computeHydroBinProximity detects capture zone and scales bin', () {
      const bounds = HydroViewportBounds(size: Size(400, 800));
      final binCenter = computeHydroBinCenter(bounds);

      final far = computeHydroBinProximity(
        bubbleTopLeft: const Offset(20, 40),
        bubbleSize: 74,
        binCenter: binCenter,
      );
      expect(far.inCaptureZone, isFalse);

      final inside = computeHydroBinProximity(
        bubbleTopLeft: Offset(binCenter.dx - 37, binCenter.dy - 37),
        bubbleSize: 74,
        binCenter: binCenter,
      );
      expect(inside.inCaptureZone, isTrue);
      expect(inside.binScale, 1.24);
    });

    test('shatter particles burst and fade cleanly over steps', () {
      var particles = spawnHydroShatterParticles(
        origin: const Offset(200, 650),
        primaryColor: const Color(0xFF38BDF8),
        accentColor: const Color(0xFFFBBF24),
        count: 36,
        seed: 7,
      );
      expect(particles.length, 36);
      expect(particles.any((p) => p.isBeam), isTrue);

      for (var i = 0; i < 6; i++) {
        particles = stepHydroShatterParticles(particles, 0.03);
      }
      expect(particles, isNotEmpty);

      for (var i = 0; i < 60; i++) {
        particles = stepHydroShatterParticles(particles, 0.03);
      }
      expect(particles, isEmpty);
    });
  });

  group('NimmyHydroBubbleOverlay Widget', () {
    testWidgets(
      'opens quick assistant sheet, confirms a real proposal, and supports bin dismiss/restore',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = await _createController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<NimmyController>.value(value: controller),
              Provider<VoiceGateway>.value(value: VoiceService()),
              Provider<PermissionService>.value(value: PermissionService()),
            ],
            child: MaterialApp(
              theme: JadugarTheme.magicalTheme,
              builder: _reduceMotion,
              home: const Scaffold(
                body: NimmyHydroBubbleOverlay(
                  child: Center(child: Text('Workspace Body')),
                ),
              ),
            ),
          ),
        );
        await _pumpTransition(tester);
        final bubble = find.byKey(const Key('hydro_assistant_bubble'));
        expect(bubble, findsOneWidget);

        await tester.tap(bubble);
        await _pumpTransition(tester);
        expect(find.text('Nimmy Hydro Assistant'), findsOneWidget);
        expect(find.text('listening'), findsOneWidget);
        await tester.tap(find.text('listening'));
        await tester.pump();
        expect(controller.orbState, NimmyOrbState.listening);

        // The actual parser/controller/tool registry must wait for confirmation.
        await tester.enterText(
          find.byType(TextField),
          'Remember that I prefer jasmine tea',
        );
        await tester.tap(find.byTooltip('Send'));
        await _pumpTransition(tester);
        expect(find.byType(ConfirmationSheet), findsOneWidget);
        expect(controller.pendingProposal?.intent, NimmyIntent.saveMemory);
        expect(controller.memories, isEmpty);
        await tester.tap(find.widgetWithText(GlowButton, 'Save memory'));
        await _pumpTransition(tester);
        expect(controller.pendingProposal, isNull);
        expect(controller.memories, hasLength(1));
        expect(controller.memories.single.content, contains('jasmine tea'));

        // Retain the sheet's explicit dismiss/restore behavior.
        await tester.tap(find.byTooltip('Dismiss bubble to bin'));
        await _pumpTransition(tester);
        expect(bubble, findsNothing);
        expect(find.text('Restore Bubble'), findsOneWidget);
        await tester.tap(find.text('Restore Bubble'));
        await _pumpTransition(tester);
        expect(bubble, findsOneWidget);

        // Also exercise the actual drag gesture and capture zone, not just the button.
        final gesture = await tester.startGesture(tester.getCenter(bubble));
        await gesture.moveBy(const Offset(-20, -20));
        await tester.pump();
        expect(find.text('BIN'), findsOneWidget);
        // The first move crosses touch slop. Use the rendered bubble position
        // for the remaining displacement rather than assuming it followed that
        // initial recognition distance.
        await gesture.moveBy(
          tester.getCenter(find.byKey(const Key('hydro_delete_bin'))) -
              tester.getCenter(bubble),
        );
        await tester.pump();
        expect(find.text('DROP'), findsOneWidget);
        await gesture.up();
        await _pumpTransition(tester);
        expect(bubble, findsNothing);
        expect(find.text('Restore Bubble'), findsOneWidget);
        await tester.tap(find.text('Restore Bubble'));
        await _pumpTransition(tester);
        expect(bubble, findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Orb animation lifecycle', () {
    testWidgets(
      'system reduced motion stops scheduled work and can resume animation',
      (tester) async {
        final reduced = ValueNotifier(true);
        addTearDown(reduced.dispose);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => ValueListenableBuilder<bool>(
              valueListenable: reduced,
              builder: (context, disabled, _) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: disabled),
                child: child!,
              ),
            ),
            home: const Scaffold(body: Center(child: NimmyOrbWidget())),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.binding.transientCallbackCount, 0);
        // Longer than the maximum random blink delay; no hidden blink should start.
        await tester.pump(const Duration(seconds: 6));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.binding.transientCallbackCount, 0);

        reduced.value = false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isTrue);
        expect(tester.binding.transientCallbackCount, greaterThan(0));

        reduced.value = true;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.binding.transientCallbackCount, 0);

        // Dispose with a normal-motion blink timer pending. Test teardown also
        // asserts that no timers survive, rather than waiting for them to expire.
        reduced.value = false;
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.binding.transientCallbackCount, 0);
      },
    );

    testWidgets('battery-saver changes pause and resume orb scheduling', (
      tester,
    ) async {
      final settings = CompanionSettingsController(
        store: InMemoryCompanionConfigStore(),
      );
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: const MaterialApp(
            home: Scaffold(body: Center(child: NimmyOrbWidget())),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);

      await settings.update(
        settings.config.copyWith(batterySaverAnimation: true),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.binding.transientCallbackCount, 0);

      await settings.update(
        settings.config.copyWith(batterySaverAnimation: false),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.binding.transientCallbackCount, 0);
    });
  });
}
