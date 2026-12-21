import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nimmy/core/router/app_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/bootstrap/app_bootstrap.dart';
import 'package:nimmy/core/config/app_config.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/main.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_service.dart';
import 'package:nimmy/services/voice/wake_word_platform.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';

class _UnavailableWakeWordPlatform extends Fake implements WakeWordPlatform {
  @override
  Stream<WakeWordEvent> get events => const Stream.empty();

  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();
}

void main() {
  testWidgets('opens the real command center and reminder composer', (tester) async {
    final repository = InMemoryNimmyRepository();
    await repository.initialize();
    final scheduler = NoopReminderScheduler();
    final parser = NimmyIntentParser(timezone: 'Asia/Kolkata');
    final registry = ToolRegistry(
      repository: repository,
      reminderScheduler: scheduler,
    );
    final controller = NimmyController(
      repository: repository,
      intentParser: parser,
      toolRegistry: registry,
    );
    await controller.initialize();
    final wakeWord = WakeWordService(platform: _UnavailableWakeWordPlatform());
    addTearDown(wakeWord.dispose);
    final companion = CompanionSettingsController(
      store: InMemoryCompanionConfigStore(),
    );
    await companion.update(companion.config.copyWith(batterySaverAnimation: true));
    final bootstrap = AppBootstrap(
      config: const AppConfig(
        supabaseUrl: '',
        supabaseAnonKey: '',
        aiBaseUrl: 'http://localhost:8000',
        defaultTimezone: 'Asia/Kolkata',
      ),
      controller: controller,
      companionSettings: companion,
      authService: AuthService(client: null),
      voiceService: VoiceService(),
      permissionService: PermissionService(),
      wakeWordService: wakeWord,
    );

    NimmyRouter.router.go('/home');
    await tester.pumpWidget(NimmyApp(bootstrap: bootstrap));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('nimmy ✦'), findsOneWidget);
    expect(find.text('Talk to Nimmy'), findsOneWidget);

    // The reminder action is lower in the real dashboard's scrolling content.
    await tester.scrollUntilVisible(
      find.text('Add reminder'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Add reminder'), findsOneWidget);
    await tester.tap(find.text('Add reminder'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final composer = tester.widget<TextField>(find.byType(TextField));
    expect(composer.controller?.text, 'Remind me ');
    expect(controller.reminders, isEmpty);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
  });
}
