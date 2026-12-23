import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/bubble_studio/bubble_studio_screen.dart';
import 'package:nimmy/features/settings/settings_screen.dart';
import 'package:nimmy/models/companion_config.dart';
import 'package:nimmy/models/nimmy_state.dart';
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

Widget _reduceMotion(BuildContext context, Widget? child) => MediaQuery(
  data: MediaQuery.of(context).copyWith(disableAnimations: true),
  child: child!,
);

Future<void> _scrollStudioTo(
  WidgetTester tester,
  Finder target, {
  double delta = 250,
}) async {
  // Studio uses a lazy ListView: the requested control may not be built yet.
  await tester.scrollUntilVisible(
    target,
    delta,
    scrollable: find.descendant(
      of: find.byType(BubbleStudioScreen),
      matching: find.byType(Scrollable),
    ),
    maxScrolls: 20,
  );
  await tester.pump();
  expect(target, findsOneWidget);
}

class _WaitingConfigStore implements CompanionConfigStore {
  String? raw;
  int writes = 0;
  Completer<void>? pending;

  @override
  Future<String?> readRaw() async => raw;

  @override
  Future<void> writeRaw(String value) async {
    writes++;
    if (pending != null) await pending!.future;
    raw = value;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('ai.nimmy.nimmy/bridge');
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, (
      call,
    ) async {
      if (call.method == 'canDrawOverlays' ||
          call.method == 'isFloatingBubbleRunning') {
        return false; // Explicit unavailable-native fixture for this widget test.
      }
      throw MissingPluginException('Unexpected bridge method: ${call.method}');
    });
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, null);
  });
  group('NimmyCompanionConfig & Controller', () {
    test('clamps bounds and preserves fields through JSON round-trip', () {
      const base = NimmyCompanionConfig();
      final modified = base.copyWith(
        orbStyle: NimmyOrbStyle.companion,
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
      expect(restored.orbStyle, NimmyOrbStyle.companion);
      expect(restored.theme, SlimeTheme.purpleMagic);
      expect(restored.hat, SlimeHat.crown);
      expect(restored.eyeStyle, SlimeEyeStyle.chibi);
      expect(restored.language, NimmyLanguage.hinglish);
      expect(restored.sleepModeEnabled, isTrue);
    });

    test('missing or unknown style selects purple model without deleting accessories', () {
      expect(const NimmyCompanionConfig().orbStyle, NimmyOrbStyle.purpleModel);
      final old = NimmyCompanionConfig.fromJson({'hat': 'crown'});
      expect(old.orbStyle, NimmyOrbStyle.purpleModel);
      expect(old.hat, SlimeHat.crown);
      expect(
        NimmyCompanionConfig.fromJson({'orbStyle': 'future'}).orbStyle,
        NimmyOrbStyle.purpleModel,
      );
      for (final style in NimmyOrbStyle.values) {
        expect(
          NimmyCompanionConfig.fromJson({'orbStyle': style.name}).orbStyle,
          style,
          reason: 'Explicit saved styles remain valid',
        );
      }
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
    for (final fail in [false, true]) {
      testWidgets(
        'style save awaits persistence and ${fail ? 'shows failure' : 'reloads the accepted selection'}',
        (tester) async {
          final store = _WaitingConfigStore();
          final companion = CompanionSettingsController(store: store);
          await companion.initialize();
          addTearDown(companion.dispose);
          await tester.pumpWidget(
            ChangeNotifierProvider.value(
              value: companion,
              child: MaterialApp(
                theme: JadugarTheme.magicalTheme,
                builder: _reduceMotion,
                home: const BubbleStudioScreen(),
              ),
            ),
          );
          await tester.pump();
          final character = find.widgetWithText(ChoiceChip, 'Character');
          await _scrollStudioTo(tester, character);
          store.pending = Completer<void>();
          await tester.tap(character);
          await tester.pump();
          final other = find.widgetWithText(ChoiceChip, 'Water droplets');
          expect(tester.widget<ChoiceChip>(other).onSelected, isNull);
          // A second selection is deliberately blocked while its write waits.
          await tester.tap(other, warnIfMissed: false);
          expect(store.writes, 1);
          expect(store.raw, isNull);
          if (fail) {
            store.pending!.completeError(StateError('fixture write failure'));
          } else {
            store.pending!.complete();
          }
          await tester.pump();
          await tester.pump();
          if (fail) {
            await _scrollStudioTo(
              tester,
              find.byKey(const Key('companion-settings-error')),
              delta: -250,
            );
            expect(find.textContaining('could not be saved'), findsOneWidget);
            expect(store.raw, isNull);
          } else {
            final restored = CompanionSettingsController(store: store);
            await restored.initialize();
            expect(restored.config.orbStyle, NimmyOrbStyle.companion);
            restored.dispose();
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets(
      'Bubble Studio switches theme and hat and persists selections',
      (tester) async {
        final nimmy = await _makeController();
        final store = InMemoryCompanionConfigStore();
        final companion = CompanionSettingsController(store: store);
        await companion.initialize();
        addTearDown(nimmy.dispose);
        addTearDown(companion.dispose);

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
              builder: _reduceMotion,
              home: const BubbleStudioScreen(),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.text('Listening'));
        await tester.pump();
        expect(nimmy.orbState, NimmyOrbState.idle);
        expect(find.text('Microphone off'), findsOneWidget);
        expect(find.text('COLOR THEME'), findsNothing);
        expect(find.text('Royal Crown'), findsNothing);
        final character = find.widgetWithText(ChoiceChip, 'Character');
        await _scrollStudioTo(tester, character);
        await tester.tap(character);
        await tester.pump();
        expect(companion.config.orbStyle, NimmyOrbStyle.companion);
        final purple = find.widgetWithText(ChoiceChip, 'Purple Magic');
        await _scrollStudioTo(tester, purple);
        await tester.tap(purple);
        await tester.pump();
        expect(companion.config.theme, SlimeTheme.purpleMagic);

        final crown = find.widgetWithText(ChoiceChip, 'Royal Crown');
        await _scrollStudioTo(tester, crown);
        await tester.tap(crown);
        await tester.pump();
        expect(companion.config.hat, SlimeHat.crown);
        await tester.pumpWidget(const SizedBox.shrink());
        final reloaded = CompanionSettingsController(store: store);
        await reloaded.initialize();
        expect(reloaded.config.orbStyle, NimmyOrbStyle.companion);
        expect(reloaded.config.theme, SlimeTheme.purpleMagic);
        expect(reloaded.config.hat, SlimeHat.crown);
        reloaded.dispose();
      },
    );

    test('personal full performance ignores saved manual and automatic saver', () async {
      final power = StreamController<bool>.broadcast(sync: true);
      final store = InMemoryCompanionConfigStore();
      await store.writeRaw('{"autoBatterySaver":true,"batterySaverAnimation":true}');
      final companion = CompanionSettingsController(
        store: store, powerMode: power.stream, allowBatterySaver: false,
      );
      await companion.initialize();
      expect(companion.config.autoBatterySaver, isFalse);
      expect(companion.config.batterySaverAnimation, isFalse);
      expect(power.hasListener, isFalse);
      await companion.update(companion.config.copyWith(
        autoBatterySaver: true, batterySaverAnimation: true, voiceVolume: 0.6,
      ));
      power.add(true);
      expect(companion.config.autoBatterySaver, isFalse);
      expect(companion.config.batterySaverAnimation, isFalse);
      expect(companion.config.voiceVolume, 0.6);
      expect(power.hasListener, isFalse);
      companion.dispose();
      await power.close();
    });

    test('auto follows system power without persisting the Android reading', () async {
      final power = StreamController<bool>.broadcast(sync: true);
      final store = InMemoryCompanionConfigStore();
      await store.writeRaw('{"batterySaverAnimation":true}');
      final first = CompanionSettingsController(store: store, powerMode: power.stream);
      await first.initialize();
      expect(first.config.batterySaverAnimation, isTrue);
      expect(first.config.autoBatterySaver, isFalse);
      expect(power.hasListener, isFalse);
      await first.update(first.config.copyWith(autoBatterySaver: true));
      power.add(true);
      expect(first.config.batterySaverAnimation, isTrue);
      await first.update(first.config.copyWith(voiceVolume: 0.6));
      first.dispose();
      expect(power.hasListener, isFalse);
      final next = CompanionSettingsController(store: store, powerMode: power.stream);
      await next.initialize();
      expect(next.config.autoBatterySaver, isTrue);
      expect(next.config.batterySaverAnimation, isFalse);
      power.add(true);
      expect(next.config.batterySaverAnimation, isTrue);
      power.add(false);
      expect(next.config.batterySaverAnimation, isFalse);
      expect(next.config.voiceVolume, 0.6);
      await next.update(next.config.copyWith(autoBatterySaver: false));
      expect(power.hasListener, isFalse);
      power.add(true);
      expect(next.config.batterySaverAnimation, isFalse);
      next.dispose();
      await power.close();
    });

    test('assistant name validates, persists and loads legacy defaults', () async {
      final store = InMemoryCompanionConfigStore();
      await store.writeRaw('{"assistantName":42}');
      final first = CompanionSettingsController(store: store);
      await first.initialize();
      expect(first.config.assistantName, 'Nimmy');
      expect(NimmyCompanionConfig.isValidAssistantName('डैबी'), isTrue);
      expect(NimmyCompanionConfig.isValidAssistantName('Dabby\nAdmin'), isFalse);
      expect(NimmyCompanionConfig.isValidAssistantName(''), isFalse);
      await first.update(first.config.copyWith(assistantName: ' Dabby '));
      first.dispose();
      final next = CompanionSettingsController(store: store);
      await next.initialize();
      expect(next.config.assistantName, 'Dabby');
      expect(next.config.copyWith(bounceEnabled: false).assistantName, 'Dabby');
      next.dispose();
    });

    testWidgets('assistant name can be edited and reset from Settings', (tester) async {
      final nimmy = await _makeController();
      final auth = AuthService(client: null);
      await auth.initialize();
      final store = InMemoryCompanionConfigStore();
      final companion = CompanionSettingsController(store: store);
      await companion.initialize();
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<NimmyController>.value(value: nimmy),
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<CompanionSettingsController>.value(value: companion),
        ],
        child: MaterialApp(theme: JadugarTheme.magicalTheme, builder: _reduceMotion,
          home: const SettingsScreen()),
      ));
      final setting = find.byKey(const Key('assistant-name-setting'));
      await tester.scrollUntilVisible(setting, 250);
      await tester.tap(setting);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('assistant-name-field')), 'Dabby');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(companion.config.assistantName, 'Dabby');
      expect(find.widgetWithText(ListTile, 'Dabby'), findsOneWidget);
      await tester.tap(setting);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(companion.config.assistantName, 'Nimmy');
      await tester.pumpWidget(const SizedBox.shrink());
      nimmy.dispose();
      auth.dispose();
      companion.dispose();
    });

    testWidgets('SettingsScreen displays appearance, animation and behavior', (
      tester,
    ) async {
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
            builder: _reduceMotion,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump();

      for (final title in ['1. APPEARANCE', '2. ANIMATION', '3. BEHAVIOR']) {
        await tester.scrollUntilVisible(find.text(title), 300);
        expect(find.text(title), findsOneWidget);
      }
      await tester.scrollUntilVisible(find.text('Battery Saver'), 350);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Battery Saver'));
      await tester.pump();
      expect(companion.config.batterySaverAnimation, isTrue);
      expect(companion.config.voiceTtsEnabled, isTrue);
      expect(find.text('Auto Battery Saver'), findsOneWidget);
      expect(find.text('Battery Saver Animation'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      nimmy.dispose();
      auth.dispose();
      companion.dispose();
    });
  });
}
