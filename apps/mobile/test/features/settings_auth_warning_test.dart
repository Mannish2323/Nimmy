import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/settings/settings_screen.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:provider/provider.dart';

class _WarningAuth extends AuthService {
  String? warning;
  bool pending = false;
  int clearCalls = 0;

  @override
  String? get sessionWarning => warning;

  @override
  bool get isOperationPending => pending;

  void reportCleanupFailure({required bool stillPending}) {
    warning =
        'The session is closed, but saved sign-in data could not be cleared.';
    pending = stillPending;
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    clearCalls++;
    warning = null;
    pending = false;
    notifyListeners();
  }
}

void main() {
  testWidgets(
    'Settings observes delayed auth cleanup warning and retry without an owner change',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = InMemoryNimmyRepository();
      await repository.initialize();
      final controller = NimmyController(
        repository: repository,
        intentParser: NimmyIntentParser(),
        toolRegistry: ToolRegistry(
          repository: repository,
          reminderScheduler: NoopReminderScheduler(),
        ),
      );
      await controller.initialize();
      final auth = _WarningAuth();
      await auth.initialize();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        auth.dispose();
      });
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<NimmyController>.value(value: controller),
            ChangeNotifierProvider<AuthService>.value(value: auth),
          ],
          child: MaterialApp(
            theme: JadugarTheme.magicalTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(auth.currentUser.id, 'local-user');
      expect(find.byKey(const Key('auth-session-warning')), findsNothing);

      // Storage can fail after the application already switched to local mode.
      // The same mounted Settings surface must still react to that later event.
      auth.reportCleanupFailure(stillPending: true);
      await tester.pumpAndSettle();
      expect(auth.currentUser.id, 'local-user');
      expect(find.byKey(const Key('auth-session-warning')), findsOneWidget);
      final retry = find.widgetWithText(TextButton, 'Clear saved sign-in data');
      expect(tester.widget<TextButton>(retry).onPressed, isNull);

      auth.reportCleanupFailure(stillPending: false);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(retry).onPressed, isNotNull);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(auth.clearCalls, 1);
      expect(find.byKey(const Key('auth-session-warning')), findsNothing);
      expect(find.text('Signed out on this device.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
