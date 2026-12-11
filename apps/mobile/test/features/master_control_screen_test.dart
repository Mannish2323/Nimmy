import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nimmy/core/network/api_client.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/control/control_catalog.dart';
import 'package:nimmy/features/control/master_control_screen.dart';
import 'package:nimmy/models/task.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/models/wake_word.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/auth/owner_lock_service.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:nimmy/services/voice/voice_preference_store.dart';
import 'package:nimmy/services/voice/wake_word_service.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_wake_word_platform.dart';

class _ConfigStore implements CompanionConfigStore {
  String? raw;
  int writes = 0;
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<String?> readRaw() async => raw;

  @override
  Future<void> writeRaw(String value) async {
    writes++;
    if (gate != null) await gate!.future;
    if (fail) throw StateError('Fixture persistence failure');
    raw = value;
  }
}

class _VoicePreferences extends VoicePreferenceStore {
  _VoicePreferences() : super(ownerId: 'owner-control-test');
  bool saved = false;
  bool fail = false;
  int writes = 0;
  Completer<void>? gate;

  @override
  Future<bool> readWakeOptIn() async => saved;

  @override
  Future<void> writeWakeOptIn(bool value) async {
    writes++;
    if (gate != null) await gate!.future;
    if (fail) throw StateError('Fixture secure storage failure');
    saved = value;
  }
}

class _OwnerPlatform implements OwnerUnlockPlatform {
  @override
  Future<bool> authenticate() async => true;

  @override
  Future<void> lock() async {}

  @override
  Future<void> openSecuritySettings() async {}
}

class _PendingApi extends NimmyApiClient {
  _PendingApi({required super.chatOnly})
    : super(baseUrl: 'https://gateway.invalid');
  final response = Completer<AiChatResponse>();
  int requests = 0;
  int cancellations = 0;

  @override
  Future<AiChatResponse> sendChatConversation(
    List<Map<String, dynamic>> messages, {
    String? accessToken,
    String? deviceId,
    String sessionId = 'mobile-session',
    String timezone = 'Asia/Kolkata',
    String source = 'text',
    Map<String, dynamic>? context,
  }) {
    requests++;
    return response.future;
  }

  @override
  void cancelActiveChatRequests() {
    cancellations++;
    // Leave the fixture response pending to exercise rejection of late replies.
    super.cancelActiveChatRequests();
  }
}

class _BlockingTaskRepository extends InMemoryNimmyRepository {
  final entered = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> saveTask(NimmyTask task) async {
    if (!entered.isCompleted) entered.complete();
    await release.future;
    await super.saveTask(task);
  }
}

class _GatedWakePlatform extends FakeWakeWordPlatform {
  final startGate = Completer<WakeWordOperationResult>();

  @override
  Future<WakeWordOperationResult> start({double threshold = .5}) async {
    await super.start(threshold: threshold);
    return startGate.future;
  }
}

class _UnconfirmedStopPlatform extends FakeWakeWordPlatform {
  @override
  Future<WakeWordOperationResult> stop() async {
    stops++;
    return const WakeWordOperationResult(
      success: false,
      status: WakeWordStatus.error,
      message: 'Fixture microphone release unconfirmed.',
    );
  }
}

class _Fixture {
  _Fixture({
    required this.controller,
    required this.companion,
    required this.store,
    required this.wake,
    required this.platform,
    required this.preferences,
    required this.lock,
    required this.router,
    required this.api,
  });

  final NimmyController controller;
  final CompanionSettingsController companion;
  final _ConfigStore store;
  final WakeWordService wake;
  final FakeWakeWordPlatform platform;
  final _VoicePreferences preferences;
  final OwnerLockService lock;
  final GoRouter router;
  final _PendingApi? api;

  static Future<_Fixture> create({
    bool configured = false,
    bool chatOnly = false,
    bool cloudSync = false,
    _ConfigStore? configStore,
    _VoicePreferences? voicePreferences,
    FakeWakeWordPlatform? wakePlatform,
    InMemoryNimmyRepository? repository,
  }) async {
    final repo = repository ?? InMemoryNimmyRepository();
    await repo.initialize();
    final api = configured ? _PendingApi(chatOnly: chatOnly) : null;
    final controller = NimmyController(
      repository: repo,
      intentParser: NimmyIntentParser(timezone: 'Asia/Kolkata'),
      toolRegistry: ToolRegistry(
        repository: repo,
        reminderScheduler: NoopReminderScheduler(),
      ),
      apiClient: api,
      accessTokenProvider: () => 'fixture-owner-token',
      chatOnlyGateway: chatOnly,
      cloudConfigured: cloudSync,
    );
    await controller.initialize();
    final store = configStore ?? _ConfigStore();
    final companion = CompanionSettingsController(store: store);
    await companion.initialize();
    final platform = wakePlatform ?? FakeWakeWordPlatform();
    final wake = WakeWordService(platform: platform);
    await wake.initialize();
    await wake.updateActivationScope(allowed: true);
    final preferences = voicePreferences ?? _VoicePreferences();
    final lock = OwnerLockService(platform: _OwnerPlatform());
    await lock.unlock();
    final routes = controlCatalog
        .expand((group) => group.entries)
        .map((entry) => Uri.parse(entry.route).path)
        .toSet();
    final router = GoRouter(
      initialLocation: '/control',
      routes: [
        GoRoute(
          path: '/control',
          builder: (_, _) => const MasterControlScreen(),
        ),
        for (final path in routes)
          GoRoute(
            path: path,
            builder: (_, state) => Scaffold(
              appBar: AppBar(title: const Text('Destination')),
              body: Text(state.uri.toString()),
            ),
          ),
      ],
    );
    return _Fixture(
      controller: controller,
      companion: companion,
      store: store,
      wake: wake,
      platform: platform,
      preferences: preferences,
      lock: lock,
      router: router,
      api: api,
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(430, 932),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<NimmyController>.value(value: controller),
          ChangeNotifierProvider<CompanionSettingsController>.value(
            value: companion,
          ),
          ChangeNotifierProvider<WakeWordService>.value(value: wake),
          ChangeNotifierProvider<OwnerLockService?>.value(value: lock),
          Provider<VoicePreferenceStore?>.value(value: preferences),
        ],
        child: MaterialApp.router(
          theme: JadugarTheme.magicalTheme,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    controller.dispose();
    companion.dispose();
    wake.dispose();
    lock.dispose();
    await platform.controller.close();
  }
}

Finder _control(String id) => find.byKey(ValueKey('control-$id'));
Finder _module(String id) => find.byKey(ValueKey('control-module-$id'));
final _search = find.byKey(const ValueKey('master-control-search'));

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const bridge = MethodChannel('ai.nimmy.nimmy/bridge');
  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, (
      call,
    ) async {
      return switch (call.method) {
        'canDrawOverlays' || 'isFloatingBubbleRunning' => false,
        _ => throw MissingPluginException(
          'Unexpected native operation: ${call.method}',
        ),
      };
    });
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge, null);
  });

  test(
    'search finds saved controls and AI connection settings by plain terms',
    () {
      for (final query in [
        'wake',
        'wake opt-in',
        'voice replies',
        'tts',
        'notifications',
      ]) {
        final ids = searchControlCatalog(query)
            .expand((group) => group.entries)
            .map((entry) => entry.id);
        expect(ids, contains('settings'), reason: query);
      }
      expect(
        searchControlCatalog('API key')
            .expand((group) => group.entries)
            .map((entry) => entry.id),
        contains('ai-connections'),
      );
      expect(
        controlCatalog
            .expand((group) => group.entries)
            .map((entry) => entry.route),
        isNot(contains('/magic-tools')),
      );
    },
  );

  testWidgets('Hinglish search opens the specific productivity tab', (
    tester,
  ) async {
    final app = await _Fixture.create();
    addTearDown(() => app.dispose(tester));
    await app.mount(tester);
    await tester.enterText(_search, '  AADAT  ');
    await tester.pumpAndSettle();
    expect(find.text('1 module found'), findsOneWidget);
    expect(_module('habits'), findsOneWidget);
    expect(_module('tasks'), findsNothing);
    await _tapVisible(tester, _module('habits'));
    expect(app.router.state.uri.toString(), '/tasks?tab=habits');
    expect(find.text('/tasks?tab=habits'), findsOneWidget);
  });

  testWidgets('multiword search and empty results can be cleared', (
    tester,
  ) async {
    final app = await _Fixture.create();
    addTearDown(() => app.dispose(tester));
    await app.mount(tester);
    await tester.enterText(_search, 'yaad dilao');
    await tester.pumpAndSettle();
    expect(_module('reminders'), findsOneWidget);
    expect(_module('memory'), findsNothing);
    await tester.enterText(_search, 'unmatched-feature-name');
    await tester.pumpAndSettle();
    expect(find.text('No modules found'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(_module('memory'), findsOneWidget);
    expect(find.text('Quick controls'), findsOneWidget);
  });

  for (final capability in const [
    (false, false, true, 'AI gateway not configured'),
    (true, true, false, 'Chat gateway configured'),
    (true, false, false, 'Full AI backend configured'),
  ]) {
    testWidgets('capability status is accurate: ${capability.$4}', (
      tester,
    ) async {
      final app = await _Fixture.create(
        configured: capability.$1,
        chatOnly: capability.$2,
        cloudSync: capability.$3,
      );
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      expect(find.text(capability.$4), findsOneWidget);
      expect(
        find.text('No successful gateway result is currently confirmed.'),
        findsOneWidget,
      );
      final supported = capability.$1 && !capability.$2;
      expect(
        tester.widget<InkWell>(_module('automations')).onTap != null,
        supported,
      );
      expect(
        tester.widget<InkWell>(_module('livekit')).onTap != null,
        supported,
      );
      expect(tester.widget<InkWell>(_module('tasks')).onTap, isNotNull);
      expect(app.api?.requests ?? 0, 0);
      expect(app.platform.starts, 0);
      if (!supported) {
        await _tapVisible(tester, _module('automations'));
        expect(app.router.state.uri.path, '/control');
        expect(
          find.text(
            capability.$2
                ? 'Unavailable with the chat-only gateway. A full AI backend is required.'
                : 'Configure a full AI backend to use this module.',
          ),
          findsNWidgets(2),
        );
      }
    });
  }

  testWidgets(
    'voice and in-app bubble controls persist without changing action review',
    (tester) async {
      final app = await _Fixture.create();
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      await _tapVisible(tester, _control('voice-replies'));
      await _tapVisible(tester, _control('floating-bubble'));

      final restored = CompanionSettingsController(store: app.store);
      await restored.initialize();
      addTearDown(restored.dispose);
      expect(restored.config.voiceTtsEnabled, isFalse);
      expect(restored.config.floatingBubbleEnabled, isFalse);
      expect(restored.config.confirmBeforeActions, isTrue);
      expect(restored.config.systemOverlayEnabled, isFalse);
      expect(app.store.writes, 2);
      expect(_control('save-error'), findsNothing);
    },
  );

  testWidgets(
    'a pending preference write blocks repeat and overlapping toggles',
    (tester) async {
      final store = _ConfigStore()..gate = Completer<void>();
      final app = await _Fixture.create(configStore: store);
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      final callback = tester
          .widget<Switch>(_control('voice-replies'))
          .onChanged!;
      callback(false);
      callback(true);
      await tester.pump();
      expect(store.writes, 1);
      expect(
        tester.widget<Switch>(_control('voice-replies')).onChanged,
        isNull,
      );
      expect(
        tester.widget<Switch>(_control('floating-bubble')).onChanged,
        isNull,
      );
      expect(tester.widget<Switch>(_control('wake')).onChanged, isNull);
      expect(find.text('Saving…'), findsOneWidget);
      store.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Switch>(_control('voice-replies')).onChanged,
        isNotNull,
      );
      expect(app.companion.config.voiceTtsEnabled, isFalse);
    },
  );

  testWidgets(
    'companion persistence failure stays visible and is not reported as saved',
    (tester) async {
      final store = _ConfigStore()..fail = true;
      final app = await _Fixture.create(configStore: store);
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      await _tapVisible(tester, _control('voice-replies'));
      expect(store.raw, isNull);
      expect(app.companion.config.voiceTtsEnabled, isFalse);
      expect(
        find.text(
          'This setting could not be saved and may reset after restart.',
        ),
        findsOneWidget,
      );
      expect(_control('save-error'), findsOneWidget);
      expect(app.companion.config.confirmBeforeActions, isTrue);
    },
  );

  testWidgets(
    'wake opt-in waits for owner preference storage and can be turned off',
    (tester) async {
      final preferences = _VoicePreferences()..gate = Completer<void>();
      final app = await _Fixture.create(voicePreferences: preferences);
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      await _tapVisible(tester, _control('wake'));
      expect(app.platform.starts, 1);
      expect(preferences.writes, 1);
      expect(preferences.saved, isFalse);
      expect(tester.widget<Switch>(_control('wake')).onChanged, isNull);
      preferences.gate!.complete();
      await tester.pumpAndSettle();
      expect(await preferences.readWakeOptIn(), isTrue);
      expect(app.wake.optedIn, isTrue);
      await _tapVisible(tester, _control('wake'));
      expect(await preferences.readWakeOptIn(), isFalse);
      expect(app.wake.optedIn, isFalse);
      expect(app.platform.stops, 1);
    },
  );

  for (final confirmedRelease in [true, false]) {
    testWidgets(
      'wake persistence failure reports confirmed release: $confirmedRelease',
      (tester) async {
        final preferences = _VoicePreferences()..fail = true;
        final platform = confirmedRelease
            ? FakeWakeWordPlatform()
            : _UnconfirmedStopPlatform();
        final app = await _Fixture.create(
          voicePreferences: preferences,
          wakePlatform: platform,
        );
        addTearDown(() => app.dispose(tester));
        await app.mount(tester);
        await _tapVisible(tester, _control('wake'));
        expect(preferences.saved, isFalse);
        expect(app.wake.optedIn, isFalse);
        expect(platform.stops, 1);
        final error = tester.widget<Text>(_control('save-error')).data!;
        if (confirmedRelease) {
          expect(error, contains('Detection is stopped for this session'));
        } else {
          expect(error, contains('microphone release is unconfirmed'));
          expect(error, isNot(contains('Detection is stopped')));
        }
      },
    );
  }

  testWidgets(
    'owner invalidation while wake starts prevents a preference write',
    (tester) async {
      final platform = _GatedWakePlatform();
      final app = await _Fixture.create(wakePlatform: platform);
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      await _tapVisible(tester, _control('wake'));
      expect(platform.starts, 1);
      app.controller.invalidateOwnerSession();
      platform.startGate.complete(
        const WakeWordOperationResult(
          success: true,
          status: WakeWordStatus.active,
          generation: 1,
        ),
      );
      await tester.pumpAndSettle();
      expect(app.preferences.writes, 0);
      expect(platform.stops, 1);
      expect(app.wake.optedIn, isFalse);
      expect(tester.widget<Switch>(_control('wake')).onChanged, isNull);
    },
  );

  testWidgets(
    'locked owner blocks both visible and stale preference callbacks',
    (tester) async {
      final app = await _Fixture.create();
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      final staleCallback = tester
          .widget<Switch>(_control('voice-replies'))
          .onChanged!;
      await app.lock.lock();
      staleCallback(false);
      await tester.pumpAndSettle();
      expect(app.store.writes, 0);
      expect(
        tester.widget<Switch>(_control('voice-replies')).onChanged,
        isNull,
      );
      expect(tester.widget<Switch>(_control('wake')).onChanged, isNull);
      expect(tester.widget<InkWell>(_module('voice')).onTap, isNull);
    },
  );

  testWidgets(
    'stop cancels the current AI request, rejects late reply and leaves audio alone',
    (tester) async {
      final app = await _Fixture.create(configured: true, chatOnly: true);
      addTearDown(() => app.dispose(tester));
      await app.mount(tester);
      expect(
        tester.widget<OutlinedButton>(_control('stop-request')).onPressed,
        isNull,
      );
      final request = app.controller.submitCommand(
        'Explain why the sky is blue',
      );
      await tester.pumpAndSettle();
      expect(app.api!.requests, 1);
      expect(app.controller.isBusy, isTrue);
      await _tapVisible(tester, _control('stop-request'));
      expect(app.api!.cancellations, 1);
      expect(app.controller.isBusy, isFalse);
      expect(app.platform.stops, 0);
      app.api!.response.complete(
        const AiChatResponse(
          reply: 'Late gateway reply',
          intent: 'general_conversation',
          toolProposals: [],
          requiresConfirmation: false,
          sessionId: 'fixture-session',
        ),
      );
      await request;
      await tester.pumpAndSettle();
      expect(app.controller.assistantMessage, isNot('Late gateway reply'));
      expect(
        tester.widget<OutlinedButton>(_control('stop-request')).onPressed,
        isNull,
      );
      expect(
        find.text(
          'Stops this request only. Microphone, voice playback and recording have separate controls.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('stop is unavailable during an entered local action commit', (
    tester,
  ) async {
    final repository = _BlockingTaskRepository();
    final app = await _Fixture.create(repository: repository);
    addTearDown(() => app.dispose(tester));
    await app.mount(tester);
    await app.controller.submitCommand('add task buy milk');
    expect(app.controller.pendingProposal, isNotNull);
    final reviewedInput =
        app.controller.pendingProposal!.input as CreateTaskInput;
    expect(reviewedInput.title, 'Buy milk');
    final confirmation = app.controller.confirmPending();
    await repository.entered.future;
    await tester.pumpAndSettle();
    expect(app.controller.isExecuting, isTrue);
    expect(
      tester.widget<OutlinedButton>(_control('stop-request')).onPressed,
      isNull,
    );
    repository.release.complete();
    await confirmation;
    await tester.pumpAndSettle();
    expect((await repository.listTasks()).single.title, reviewedInput.title);
  });

  for (final layout in const [
    (Size(320, 740), 2.0, 'narrow screen with double-size text'),
    (Size(840, 390), 1.0, 'two-column landscape screen'),
  ]) {
    testWidgets('controls and search work on a ${layout.$3}', (tester) async {
      final app = await _Fixture.create();
      addTearDown(() => app.dispose(tester));
      await app.mount(tester, size: layout.$1, textScale: layout.$2);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(_control('voice-replies')).height,
        greaterThanOrEqualTo(48),
      );
      if (layout.$1.width > 720) {
        expect(
          tester.getTopLeft(_module('tasks')).dx,
          greaterThan(tester.getTopLeft(_module('voice')).dx),
        );
      }
      await _tapVisible(tester, _control('voice-replies'));
      expect(app.companion.config.voiceTtsEnabled, isFalse);
      await tester.ensureVisible(_search);
      await tester.pumpAndSettle();
      await tester.enterText(_search, 'lakshya');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_module('goals'), findsOneWidget);
      await _tapVisible(tester, _module('goals'));
      expect(app.router.state.uri.toString(), '/tasks?tab=goals');
      expect(tester.takeException(), isNull);
    });
  }
}
