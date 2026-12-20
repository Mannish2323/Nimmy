import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nimmy/core/state/companion_settings_controller.dart';
import 'package:nimmy/core/state/nimmy_controller.dart';
import 'package:nimmy/core/theme/jadugar_theme.dart';
import 'package:nimmy/features/bubble_studio/bubble_studio_screen.dart';
import 'package:nimmy/features/companion/companion_screen.dart';
import 'package:nimmy/features/companion/companion_view_controller.dart';
import 'package:nimmy/features/nimmy_orb/purple_companion_portrait.dart';
import 'package:nimmy/models/nimmy_state.dart';
import 'package:nimmy/services/ai/intent_parser.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';
import 'package:nimmy/services/tools/tool_registry.dart';
import 'package:provider/provider.dart';

/// Only the native WebView/GPU boundary is replaced. Routes, rendering policy,
/// controller, settings and per-instance MethodChannel protocol are real.
class _NativeBoundary {
  final ids = <int>[];
  final calls = <(int, MethodCall)>[];
  final removed = <int>[];
  bool accepted = true;
  bool replayReadyOnAttach = false;
  Completer<bool>? pendingCamera;
  final _replayed = <int>{};

  MethodChannel channel(int id) =>
      MethodChannel('ai.nimmy.nimmy/companion/$id');

  int register() {
    final id = ids.length + 1;
    ids.add(id);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel(id), (call) async {
          calls.add((id, call));
          if (call.method == 'rotate' ||
              call.method == 'zoom' ||
              call.method == 'resetView') {
            final pending = pendingCamera;
            if (pending != null) {
              pendingCamera = null;
              return pending.future;
            }
          }
          if (call.method == 'update' &&
              replayReadyOnAttach &&
              _replayed.add(id)) {
            scheduleMicrotask(() => unawaited(send(id, 'ready')));
          }
          return accepted;
        });
    return id;
  }

  Future<void> send(int id, String type) => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .handlePlatformMessage(
        channel(id).name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('event', {'type': type}),
        ),
        null,
      )
      .then<void>((_) {});

  Future<void> emit(WidgetTester tester, int id, String type) async {
    final response = send(id, type);
    await tester.pump();
    await response;
    await tester.pump();
  }

  Map<Object?, Object?> get lastUpdate =>
      calls.lastWhere((entry) => entry.$2.method == 'update').$2.arguments
          as Map;

  Widget build(
    BuildContext context,
    ValueChanged<int> created,
    Map<String, Object> initial,
  ) => _FakeNativeView(boundary: this, created: created);

  void dispose() {
    for (final id in ids) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel(id), null);
    }
  }
}

class _FakeNativeView extends StatefulWidget {
  const _FakeNativeView({required this.boundary, required this.created});
  final _NativeBoundary boundary;
  final ValueChanged<int> created;

  @override
  State<_FakeNativeView> createState() => _FakeNativeViewState();
}

class _FakeNativeViewState extends State<_FakeNativeView> {
  late final int id;
  @override
  void initState() {
    super.initState();
    id = widget.boundary.register();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.created(id);
    });
  }

  @override
  void dispose() {
    widget.boundary.removed.add(id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

class _Fixture {
  _Fixture(this.controller, this.settings, this.native);
  final NimmyController controller;
  final CompanionSettingsController settings;
  final _NativeBoundary? native;
  final reduced = ValueNotifier(false);
  late GoRouter router;
  bool _disposed = false;

  static Future<_Fixture> create({_NativeBoundary? native}) async {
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
    return _Fixture(
      controller,
      CompanionSettingsController(store: InMemoryCompanionConfigStore()),
      native,
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    Size size = const Size(430, 932),
    double textScale = 1,
    String initialLocation = '/companion',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('Home destination')),
        ),
        GoRoute(
          path: '/bubble-studio',
          builder: (_, _) => const BubbleStudioScreen(),
        ),
        GoRoute(
          path: '/companion',
          builder: (_, _) =>
              CompanionScreen(platformViewBuilder: native?.build),
        ),
        GoRoute(
          path: '/cover',
          builder: (_, _) =>
              Scaffold(appBar: AppBar(title: const Text('Other screen'))),
        ),
      ],
    );
    addTearDown(() => dispose(tester));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<NimmyController>.value(value: controller),
          ChangeNotifierProvider<CompanionSettingsController>.value(
            value: settings,
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: JadugarTheme.magicalTheme,
          builder: (context, child) => ValueListenableBuilder<bool>(
            valueListenable: reduced,
            builder: (context, disabled, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: disabled,
                textScaler: TextScaler.linear(textScale),
              ),
              child: child!,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  }

  Future<void> dispose(WidgetTester tester) async {
    if (_disposed) return;
    _disposed = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    router.dispose();
    controller.dispose();
    settings.dispose();
    reduced.dispose();
    native?.dispose();
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render payload is bounded and includes only visual state', () {
    for (final state in NimmyOrbState.values) {
      final data = CompanionRenderState(
        state: state,
        audioLevel: double.nan,
      ).toNative();
      expect(data.keys.toSet(), {
        'state',
        'audioLevel',
        'motionEnabled',
        'active',
        'powerSave',
      });
      expect([
        'idle',
        'listening',
        'thinking',
        'speaking',
      ], contains(data['state']));
      expect(data['audioLevel'], 0.0);
    }
    expect(
      const CompanionRenderState(audioLevel: 4).toNative()['audioLevel'],
      1.0,
    );
    expect(
      const CompanionRenderState(audioLevel: -4).toNative()['audioLevel'],
      0.0,
    );
    expect(
      const CompanionRenderState(state: NimmyOrbState.executing)
          .toNative()['state'],
      'thinking',
    );
    expect(
      const CompanionRenderState(state: NimmyOrbState.error)
          .toNative()['state'],
      'idle',
    );
  });

  testWidgets(
    'camera commands wait for readiness and stop after inactive/dispose',
    (tester) async {
      final native = _NativeBoundary();
      final id = native.register();
      final viewer = CompanionViewController();
      addTearDown(native.dispose);
      addTearDown(viewer.dispose);
      viewer.update(const CompanionRenderState(active: true));
      await viewer.attach(id);
      expect(await viewer.rotate(30), isFalse);
      await native.emit(tester, id, 'ready');
      expect(await viewer.rotate(double.infinity), isFalse);
      expect(await viewer.rotate(400), isTrue);
      expect(native.calls.last.$2.arguments, 90.0);
      expect(await viewer.zoom(-4), isTrue);
      expect(native.calls.last.$2.arguments, -1.0);
      viewer.update(const CompanionRenderState(active: false));
      expect(await viewer.resetView(), isFalse);
      viewer.dispose();
      await tester.pump();
      final callCount = native.calls.length;
      await native.emit(tester, id, 'ready');
      expect(await viewer.rotate(20), isFalse);
      expect(native.calls.length, callCount);
    },
  );

  testWidgets(
    'a camera rejected during backgrounding leaves the viewer ready',
    (tester) async {
      final native = _NativeBoundary();
      final id = native.register();
      final viewer = CompanionViewController();
      addTearDown(native.dispose);
      addTearDown(viewer.dispose);
      viewer.update(const CompanionRenderState(active: true));
      await viewer.attach(id);
      await native.emit(tester, id, 'ready');

      final pending = Completer<bool>();
      native.pendingCamera = pending;
      final camera = viewer.rotate(20);
      await tester.pump();
      viewer.update(const CompanionRenderState(active: false));
      pending.complete(false);
      await tester.pump();
      expect(await camera, isFalse);
      expect(viewer.loadState, CompanionLoadState.ready);
      expect(viewer.canInteract, isFalse);

      viewer.update(const CompanionRenderState(active: true));
      await tester.pump();
      expect(viewer.canInteract, isTrue);
      expect(await viewer.zoom(0.1), isTrue);
      expect(viewer.loadState, CompanionLoadState.ready);
    },
  );

  testWidgets(
    'Studio opens the real companion route and Back restores the preview',
    (tester) async {
      final native = _NativeBoundary();
      final fixture = await _Fixture.create(native: native);
      fixture.reduced.value = true;
      await fixture.mount(tester, initialLocation: '/bubble-studio');
      expect(native.ids, isEmpty);
      expect(find.byType(PurpleCompanionPortrait), findsOneWidget);
      await tester.tap(find.text('Listening'));
      await tester.pump();
      expect(fixture.controller.orbState, NimmyOrbState.idle);
      await _tap(tester, find.byKey(const Key('open-3d-companion')));
      // Router updates can build on the following frame, and HeroController
      // temporarily lays a newly pushed route out offstage. Read its timing
      // only after that real route has mounted, even during that layout pass.
      final pushedScreen = find.byType(CompanionScreen, skipOffstage: false);
      for (
        var frame = 0;
        frame < 10 && pushedScreen.evaluate().isEmpty;
        frame++
      ) {
        await tester.pump();
      }
      expect(pushedScreen, findsOneWidget);
      final companionRoute = ModalRoute.of(tester.element(pushedScreen))!;
      await tester.pump(companionRoute.transitionDuration);
      await tester.pump();
      expect(fixture.router.state.uri.path, '/companion');
      expect(find.byType(CompanionScreen), findsOneWidget);
      final viewId = native.ids.single;
      await native.emit(tester, viewId, 'ready');
      expect(native.lastUpdate['state'], 'idle');
      var routeCompleted = false;
      unawaited(
        companionRoute.completed.then((_) {
          routeCompleted = true;
        }),
      );
      await tester.tap(find.byTooltip('Back'));
      // A changed router path or elapsed animation duration does not prove
      // overlay removal. Observe the route's actual disposal boundary without
      // waiting for Studio's independent animations to settle.
      for (var frame = 0; frame < 120 && !routeCompleted; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        routeCompleted,
        isTrue,
        reason:
            'Back must finish the route transition and remove its overlay. '
            'Animation: ${companionRoute.animation?.status}; '
            'active: ${companionRoute.isActive}.',
      );
      await tester.pump();
      expect(fixture.router.state.uri.path, '/bubble-studio');
      expect(native.removed, [viewId]);
      expect(
        native.calls
            .where((entry) => entry.$2.method == 'dispose')
            .map((entry) => entry.$1),
        [viewId],
      );
      expect(find.byType(_FakeNativeView, skipOffstage: false), findsNothing);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Listening'))
            .selected,
        isTrue,
      );
      expect(fixture.controller.orbState, NimmyOrbState.idle);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'early ready replay completes loading and duplicate ready is harmless',
    (tester) async {
      final native = _NativeBoundary()..replayReadyOnAttach = true;
      final fixture = await _Fixture.create(native: native);
      await fixture.mount(tester);
      await tester.pump();
      expect(find.textContaining('Companion:'), findsOneWidget);
      await native.emit(tester, native.ids.single, 'ready');
      await tester.pump(const Duration(seconds: 21));
      expect(find.text('Retry 3D view'), findsNothing);
      expect(fixture.controller.orbState, NimmyOrbState.idle);
      expect(native.calls.map((entry) => entry.$2.method).toSet(), {'update'});
    },
  );

  testWidgets(
    'load failure retries with a new instance and ignores an old ready',
    (tester) async {
      final native = _NativeBoundary();
      final fixture = await _Fixture.create(native: native);
      await fixture.mount(tester);
      expect(find.text('Loading the 3D companion…'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Rotate left'),
            )
            .onPressed,
        isNull,
      );
      final oldId = native.ids.single;
      await native.emit(tester, oldId, 'error');
      expect(native.removed, contains(oldId));
      await _tap(tester, find.text('Retry 3D view'));
      await tester.pump();
      expect(native.ids, hasLength(2));
      await native.emit(tester, oldId, 'ready');
      expect(find.text('Loading the 3D companion…'), findsOneWidget);
      await native.emit(tester, native.ids.last, 'ready');
      expect(find.textContaining('Companion:'), findsOneWidget);
      await _tap(tester, find.text('Rotate right'));
      expect(native.calls.last.$2.method, 'rotate');
      expect(native.calls.last.$2.arguments, 20.0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('rejected native creation becomes a usable preview', (
    tester,
  ) async {
    final native = _NativeBoundary()..accepted = false;
    final fixture = await _Fixture.create(native: native);
    await fixture.mount(tester);
    expect(find.text('Retry 3D view'), findsOneWidget);
    expect(native.removed, contains(native.ids.single));
    await tester.tap(find.byTooltip('Home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(fixture.router.state.uri.path, '/home');
  });

  testWidgets(
    'unresolved load times out and late readiness cannot claim success',
    (tester) async {
      final native = _NativeBoundary();
      final fixture = await _Fixture.create(native: native);
      await fixture.mount(tester);
      await tester.pump(const Duration(seconds: 21));
      expect(find.text('Retry 3D view'), findsOneWidget);
      await native.emit(tester, native.ids.single, 'ready');
      expect(find.text('Retry 3D view'), findsOneWidget);
      expect(find.textContaining('Companion:'), findsNothing);
    },
  );

  testWidgets(
    'hidden routes, lifecycle, motion preferences and owner close gate rendering',
    (tester) async {
      final native = _NativeBoundary();
      final fixture = await _Fixture.create(native: native);
      await fixture.mount(tester);
      await native.emit(tester, native.ids.single, 'ready');
      expect(native.lastUpdate['active'], isTrue);
      unawaited(fixture.router.push<void>('/cover'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(native.lastUpdate['active'], isFalse);
      fixture.router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(native.lastUpdate['active'], isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(native.lastUpdate['active'], isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(native.lastUpdate['active'], isTrue);
      fixture.reduced.value = true;
      await tester.pump();
      expect(native.lastUpdate['motionEnabled'], isFalse);
      fixture.reduced.value = false;
      await fixture.settings.update(
        fixture.settings.config.copyWith(batterySaverAnimation: true),
      );
      await tester.pump();
      expect(native.lastUpdate['powerSave'], isTrue);
      expect(native.lastUpdate['motionEnabled'], isFalse);
      fixture.controller.invalidateOwnerSession();
      await tester.pump();
      expect(native.lastUpdate['active'], isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unsupported platform retains the portrait and navigation without native calls',
    (tester) async {
      final fixture = await _Fixture.create();
      await fixture.mount(tester);
      expect(find.textContaining('available on Android'), findsOneWidget);
      expect(find.byType(AndroidView), findsNothing);
      expect(find.text('Retry 3D view'), findsNothing);
      await tester.tap(find.byTooltip('Home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(fixture.router.state.uri.path, '/home');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'narrow large-text camera controls remain reachable and return Home',
    (tester) async {
      final native = _NativeBoundary();
      final fixture = await _Fixture.create(native: native);
      await fixture.mount(tester, size: const Size(320, 740), textScale: 2);
      await native.emit(tester, native.ids.single, 'ready');
      await _tap(tester, find.text('Reset view'));
      expect(native.calls.last.$2.method, 'resetView');
      final button = find.widgetWithText(OutlinedButton, 'Reset view');
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(fixture.router.state.uri.path, '/home');
    },
  );
}
