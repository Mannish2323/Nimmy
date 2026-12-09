import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/nimmy_orb/hydro_bubble_physics.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_hydro_bubble_overlay.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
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

void main() {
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

      final rightSnap = snapHydroBubbleToEdge(const Offset(270, 240), 74, bounds);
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
    testWidgets('opens quick assistant sheet, stages confirmation, and supports bin dismiss/restore', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = await _createController();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NimmyController>.value(value: controller),
            Provider<VoiceGateway>.value(value: VoiceService()),
            Provider<PermissionService>.value(value: PermissionService()),
          ],
          child: MaterialApp(
            theme: JadugarTheme.magicalTheme,
            home: const Scaffold(
              body: NimmyHydroBubbleOverlay(
                child: Center(child: Text('Workspace Body')),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('hydro_assistant_bubble')), findsOneWidget);

      // Tap bubble to open AI Assistant command panel
      await tester.tap(find.byKey(const Key('hydro_assistant_bubble')));
      await tester.pumpAndSettle();

      expect(find.text('Nimmy Hydro Assistant'), findsOneWidget);
      expect(find.text('listening'), findsOneWidget);

      // Switch state pill to listening and verify controller reflects state
      await tester.tap(find.text('listening'));
      await tester.pump();
      expect(controller.orbState, NimmyOrbState.listening);

      // Dismiss bubble via panel's bin icon -> triggers shatter + Restore Bubble pill
      await tester.tap(find.byTooltip('Dismiss bubble to bin'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const Key('hydro_assistant_bubble')), findsNothing);
      expect(find.text('Restore Bubble'), findsOneWidget);

      // Restore bubble cleanly
      await tester.tap(find.text('Restore Bubble'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const Key('hydro_assistant_bubble')), findsOneWidget);
    });
  });
}
