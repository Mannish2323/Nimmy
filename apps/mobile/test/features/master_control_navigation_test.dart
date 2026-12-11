import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/core/bootstrap/app_bootstrap.dart';
import 'package:nimmy/core/config/app_config.dart';
import 'package:nimmy/core/router/app_router.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/features/tasks/tasks_screen.dart';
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
import 'package:nimmy/widgets/nimmy_dialog.dart';

// Routes, app providers, controller and destination widgets use production code.
// Persistence is in-memory; native, microphone and permission APIs are fakes.
class _NavigationWakePlatform implements WakeWordPlatform {
  final eventsController = StreamController<WakeWordEvent>.broadcast();

  @override
  Stream<WakeWordEvent> get events => eventsController.stream;

  @override
  Future<WakeWordCapabilities> capabilities() async =>
      const WakeWordCapabilities.unavailable();

  @override
  Future<WakeWordOperationResult> start({double threshold = 0.5}) async =>
      const WakeWordOperationResult(success: false);

  @override
  Future<WakeWordOperationResult> stop() async => const WakeWordOperationResult(
    success: true,
    status: WakeWordStatus.stopped,
    audioReleased: true,
  );

  @override
  Future<WakeWordOperationResult> pause({required String reason}) => stop();

  @override
  Future<WakeWordOperationResult> resume() => start();
}

class _NavigationVoice implements VoiceGateway {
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
  }) async =>
      const VoiceCaptureStartResult(VoiceCaptureStartStatus.unavailable);

  @override
  Future<void> stopListening() async {}

  @override
  Future<void> cancelListening() async {}

  @override
  Future<bool> speak(String text) async => false;

  @override
  Future<bool> stopSpeaking() async => true;

  @override
  Future<void> shutdown() async {}
}

class _NavigationPermissions extends PermissionService {
  @override
  Future<NimmyPermissionStatus> status(NimmyPermission permission) async =>
      NimmyPermissionStatus.denied;

  @override
  Future<NimmyPermissionStatus> request(NimmyPermission permission) async =>
      NimmyPermissionStatus.denied;

  @override
  Future<bool> openSettings() async => false;
}

class _NavigationApp {
  _NavigationApp(this.bootstrap, this.platform);

  final AppBootstrap bootstrap;
  final _NavigationWakePlatform platform;
  static const bridge = MethodChannel('ai.nimmy.nimmy/bridge');
  bool _disposed = false;

  static Future<_NavigationApp> mount(
    WidgetTester tester, {
    String route = '/home',
  }) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          return switch (call.method) {
            'canDrawOverlays' || 'isFloatingBubbleRunning' => false,
            _ => throw MissingPluginException(
              'No native operation is supplied by this navigation fixture.',
            ),
          };
        });

    final repository = InMemoryNimmyRepository();
    await repository.initialize();
    final controller = NimmyController(
      repository: repository,
      intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
      chatOnlyGateway: true,
      toolRegistry: ToolRegistry(
        repository: repository,
        reminderScheduler: NoopReminderScheduler(),
      ),
    );
    await controller.initialize();
    final companion = CompanionSettingsController(
      store: InMemoryCompanionConfigStore(),
    );
    await companion.update(
      companion.config.copyWith(
        floatingBubbleEnabled: false,
        bounceEnabled: false,
        batterySaverAnimation: true,
      ),
    );
    final platform = _NavigationWakePlatform();
    final bootstrap = AppBootstrap(
      config: const AppConfig(
        supabaseUrl: '',
        supabaseAnonKey: '',
        aiBaseUrl: '',
        defaultTimezone: 'Asia/Kolkata',
        aiGatewayMode: 'chat_only',
      ),
      controller: controller,
      authService: AuthService(client: null),
      voiceService: _NavigationVoice(),
      permissionService: _NavigationPermissions(),
      wakeWordService: WakeWordService(platform: platform),
      companionSettings: companion,
    );
    final app = _NavigationApp(bootstrap, platform);
    // Register before the first frame as well as disposing in each test's
    // finally block: a mount failure must not leak the shared router's tree.
    addTearDown(() => app.dispose(tester));
    NimmyRouter.router.go(route);
    await tester.pumpWidget(NimmyApp(bootstrap: bootstrap));
    await _finishRouteTransition(tester);
    expect(tester.takeException(), isNull);
    return app;
  }

  Future<void> dispose(WidgetTester tester) async {
    if (_disposed) return;
    _disposed = true;
    // Unmount the coordinator first, so listeners cannot outlive their owners.
    try {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    } finally {
      NimmyRouter.router.go('/home');
      bootstrap.controller.dispose();
      bootstrap.wakeWordService.dispose();
      bootstrap.authService.dispose();
      bootstrap.companionSettings.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, null);
      await platform.eventsController.close();
    }
  }
}

Future<void> _finishRouteTransition(WidgetTester tester) async {
  // Bound route animation time; a continuously animated companion must not
  // turn navigation checks into an unbounded pumpAndSettle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void _expectProductivityTab(WidgetTester tester, int index, String emptyState) {
  expect(NimmyRouter.router.state.uri.path, '/tasks');
  expect(find.byType(TasksScreen), findsOneWidget);
  expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, index);
  expect(find.text(emptyState).hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('Home opens Master Control and Back returns to Home', (
    tester,
  ) async {
    final app = await _NavigationApp.mount(tester);
    try {
      final entry = find.byKey(const Key('home_master_control'));
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await _finishRouteTransition(tester);

      expect(NimmyRouter.router.state.uri.path, '/control');
      expect(find.widgetWithText(AppBar, 'Master Control'), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Home'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/home');
      expect(find.byKey(const Key('home_master_control')), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Master Control'), findsNothing);
      expect(find.widgetWithText(InkResponse, 'Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('More opens the same Master Control destination', (tester) async {
    final app = await _NavigationApp.mount(tester);
    try {
      await tester.tap(find.widgetWithText(InkResponse, 'More'));
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/more');
      expect(find.text('Master Control').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Master Control'));
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/control');
      expect(find.widgetWithText(AppBar, 'Master Control'), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'More'), findsNothing);

      await tester.pageBack();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/more');
      expect(find.text('Master Control').hitTestable(), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'More'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('Master Control opens a shell module and Back restores search', (
    tester,
  ) async {
    final app = await _NavigationApp.mount(tester);
    try {
      final homeEntry = find.byKey(const Key('home_master_control'));
      await tester.scrollUntilVisible(
        homeEntry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(homeEntry);
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/control');

      final search = find.byKey(const Key('master-control-search'));
      await tester.enterText(search, 'projects');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      final projects = find.byKey(const Key('control-module-projects'));
      await tester.scrollUntilVisible(
        projects,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(projects);
      await _finishRouteTransition(tester);

      _expectProductivityTab(tester, 1, 'No projects yet');
      expect(find.widgetWithText(InkResponse, 'Tasks'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Both pages share the shell navigator, while only Tasks shows its bar.
      // Exercise the real system Back dispatcher, retaining directory state.
      await tester.binding.handlePopRoute();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/control');
      expect(find.widgetWithText(AppBar, 'Master Control'), findsOneWidget);
      expect(tester.widget<TextField>(search).controller?.text, 'projects');
      expect(projects.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Tasks'), findsNothing);

      await tester.pageBack();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/home');
      expect(find.byKey(const Key('home_master_control')), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('direct Master Control keeps search across a root modal', (
    tester,
  ) async {
    final app = await _NavigationApp.mount(tester, route: '/control');
    try {
      expect(find.widgetWithText(AppBar, 'Master Control'), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Home'), findsNothing);
      expect(find.byTooltip('Home'), findsOneWidget);
      final search = find.byKey(const Key('master-control-search'));
      await tester.enterText(search, 'audit');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      final audit = find.byKey(const Key('control-module-audit'));
      await tester.scrollUntilVisible(
        audit,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(audit);
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/audit');
      expect(find.widgetWithText(AppBar, 'Activity'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/control');
      expect(tester.widget<TextField>(search).controller?.text, 'audit');
      expect(audit.hitTestable(), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Home'), findsNothing);

      // A direct link has no Home page below it. It can still push a shell
      // destination after dismissing a root modal, and Back returns here.
      await tester.enterText(search, 'projects');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.tap(find.byKey(const Key('control-module-projects')));
      await _finishRouteTransition(tester);
      _expectProductivityTab(tester, 1, 'No projects yet');
      expect(tester.takeException(), isNull);

      await tester.binding.handlePopRoute();
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/control');
      expect(tester.widget<TextField>(search).controller?.text, 'projects');
      expect(find.widgetWithText(InkResponse, 'Home'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Home'));
      await _finishRouteTransition(tester);
      expect(NimmyRouter.router.state.uri.path, '/home');
      expect(find.byKey(const Key('home_master_control')), findsOneWidget);
      expect(find.widgetWithText(InkResponse, 'Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });

  for (final destination in const [
    ('projects', 1, 'No projects yet', 'New Project', 'Project Name'),
    ('goals', 2, 'No active goals', 'New Goal', 'Goal Title'),
    (
      'habits',
      3,
      'No habits tracked',
      'New Habit',
      'Habit Name (e.g. Read 20 mins)',
    ),
  ]) {
    testWidgets('${destination.$1} deep link opens its tab and create form', (
      tester,
    ) async {
      final app = await _NavigationApp.mount(
        tester,
        route: '/tasks?tab=${destination.$1}',
      );
      try {
        _expectProductivityTab(tester, destination.$2, destination.$3);
        await tester.tap(find.byTooltip('Create new item'));
        await _finishRouteTransition(tester);

        final dialog = find.byType(NimmyDialog);
        expect(dialog, findsOneWidget);
        expect(tester.widget<NimmyDialog>(dialog).title, destination.$4);
        final titleField = find.descendant(
          of: dialog,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText == destination.$5,
          ),
        );
        expect(titleField.hitTestable(), findsOneWidget);

        await tester.tap(
          find.descendant(of: dialog, matching: find.text('Cancel')),
        );
        await _finishRouteTransition(tester);
        expect(find.byType(NimmyDialog), findsNothing);
        _expectProductivityTab(tester, destination.$2, destination.$3);
        expect(app.bootstrap.controller.projects, isEmpty);
        expect(app.bootstrap.controller.goals, isEmpty);
        expect(app.bootstrap.controller.habits, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await app.dispose(tester);
      }
    });
  }

  testWidgets('changing a tasks query updates the existing destination tab', (
    tester,
  ) async {
    final app = await _NavigationApp.mount(
      tester,
      route: '/tasks?tab=projects',
    );
    try {
      _expectProductivityTab(tester, 1, 'No projects yet');
      NimmyRouter.router.go('/tasks?tab=goals');
      await _finishRouteTransition(tester);
      _expectProductivityTab(tester, 2, 'No active goals');

      NimmyRouter.router.go('/tasks?tab=habits');
      await _finishRouteTransition(tester);
      _expectProductivityTab(tester, 3, 'No habits tracked');

      // An invalid query must also reset a previously selected non-task tab.
      NimmyRouter.router.go('/tasks?tab=not-a-tab');
      await _finishRouteTransition(tester);
      _expectProductivityTab(tester, 0, 'No tasks found');
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });

  testWidgets('an invalid productivity deep link falls back to Tasks', (
    tester,
  ) async {
    final app = await _NavigationApp.mount(
      tester,
      route: '/tasks?tab=not-a-tab',
    );
    try {
      _expectProductivityTab(tester, 0, 'No tasks found');
      expect(find.text('Create Task').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await app.dispose(tester);
    }
  });
}
