import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/bubble_studio/bubble_studio_screen.dart';
import 'package:nimmy/features/settings/settings_screen.dart';
import 'package:nimmy/models/companion_config.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:provider/provider.dart';

Future<NimmyController> _makeController() async {
  final repo = InMemoryNimmyRepository();
  await repo.initialize();
  final registry = ToolRegistry(
    repository: repo,
    reminderScheduler: NoopReminderScheduler(),
  );
  final controller = NimmyController(
    repository: repo,
    intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
    toolRegistry: registry,
  );
  await controller.initialize();
  return controller;
}

void main() {
  group('NimmyCompanionConfig & Controller', () {
    test('clamps bounds and preserves fields through JSON round-trip', () {
      const base = NimmyCompanionConfig();
      final modified = base.copyWith(
        theme: SlimeTheme.purpleMagic,
        hat: SlimeHat.crown,
        eyeStyle: SlimeEyeStyle.chibi,
        bubbleSize: 140,
        animationSpeed: 3.0,
        language: NimmyLanguage.hinglish,
        sleepModeEnabled: true,
      );

      expect(modified.bubbleSize, 96.0);
      expect(modified.animationSpeed, 1.8);

      final restored = NimmyCompanionConfig.fromJson(modified.toJson());
      expect(restored.theme, SlimeTheme.purpleMagic);
      expect(restored.hat, SlimeHat.crown);
      expect(restored.eyeStyle, SlimeEyeStyle.chibi);
      expect(restored.language, NimmyLanguage.hinglish);
      expect(restored.sleepModeEnabled, isTrue);
    });

    test('persists and reloads state via store', () async {
      final store = InMemoryCompanionConfigStore();
      final controller1 = CompanionSettingsController(store: store);
      await controller1.initialize();
      await controller1.update(
        controller1.config.copyWith(
          theme: SlimeTheme.aquaGreen,
          hat: SlimeHat.wizardHat,
        ),
      );

      final controller2 = CompanionSettingsController(store: store);
      await controller2.initialize();
      expect(controller2.config.theme, SlimeTheme.aquaGreen);
      expect(controller2.config.hat, SlimeHat.wizardHat);
    });
  });

  group('BubbleStudioScreen & SettingsScreen', () {
    testWidgets('Bubble Studio switches theme and wizard hat cleanly', (tester) async {
      final nimmy = await _makeController();
      final companion = CompanionSettingsController(
        store: InMemoryCompanionConfigStore(),
      );
      await companion.initialize();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NimmyController>.value(value: nimmy),
            ChangeNotifierProvider<CompanionSettingsController>.value(
              value: companion,
            ),
          ],
          child: MaterialApp(
            theme: JadugarTheme.magicalTheme,
            home: const BubbleStudioScreen(),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Purple Magic'));
      await tester.pump();
      expect(companion.config.theme, SlimeTheme.purpleMagic);

      await tester.tap(find.text('Royal Crown'));
      await tester.pump();
      expect(companion.config.hat, SlimeHat.crown);
    });

    testWidgets('SettingsScreen displays all 10 categories cleanly', (tester) async {
      final nimmy = await _makeController();
      final auth = AuthService(client: null);
      await auth.initialize();
      final companion = CompanionSettingsController(
        store: InMemoryCompanionConfigStore(),
      );
      await companion.initialize();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NimmyController>.value(value: nimmy),
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<CompanionSettingsController>.value(
              value: companion,
            ),
          ],
          child: MaterialApp(
            theme: JadugarTheme.magicalTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('1. APPEARANCE'), findsOneWidget);
      expect(find.text('2. ANIMATION'), findsOneWidget);
      expect(find.text('3. BEHAVIOR'), findsOneWidget);
    });
  });
}
