import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../services/auth/owner_lock_service.dart';
import '../nimmy_orb/hydro_droplet_orb.dart';
import 'companion_view_controller.dart';

typedef CompanionPlatformViewBuilder = Widget Function(
  BuildContext context,
  ValueChanged<int> onCreated,
  Map<String, Object> initialState,
);

/// The native boundary can be substituted in widget tests; app navigation,
/// controller state and preference persistence remain the production paths.
class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key, this.platformViewBuilder});

  @visibleForTesting
  final CompanionPlatformViewBuilder? platformViewBuilder;

  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen>
    with WidgetsBindingObserver {
  static const _poster = 'assets/companion/nimmy-purple-ai-poster.webp';
  late CompanionViewController _viewer;
  Timer? _loadTimer;
  int _generation = 0;
  bool _foreground = true;
  bool _stateQueued = false;

  bool get _supported =>
      widget.platformViewBuilder != null ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _createViewer();
  }

  void _createViewer() {
    _viewer = CompanionViewController()..addListener(_viewerChanged);
    if (_supported) {
      final generation = _generation;
      _loadTimer = Timer(const Duration(seconds: 20), () {
        if (mounted &&
            generation == _generation &&
            _viewer.loadState == CompanionLoadState.loading) {
          _viewer.fail();
        }
      });
    }
  }

  void _viewerChanged() {
    if (!mounted) return;
    if (_viewer.loadState != CompanionLoadState.loading) _loadTimer?.cancel();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _queueStateSync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (mounted) {
      _syncState();
      setState(() {});
    }
  }

  OwnerLockService? _ownerLock() {
    try {
      return context.read<OwnerLockService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  CompanionRenderState _renderState() {
    final config = context.read<CompanionSettingsController>().config;
    final controller = context.read<NimmyController>();
    return CompanionRenderState(
      state: controller.orbState,
      // This screen does not acquire a microphone or invent a measured level.
      motionEnabled:
          config.bounceEnabled &&
          !MediaQuery.disableAnimationsOf(context) &&
          !config.batterySaverAnimation,
      active:
          _foreground &&
          TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent == true &&
          controller.sessionActive &&
          (_ownerLock()?.unlocked ?? true),
      powerSave: config.batterySaverAnimation,
    );
  }

  void _queueStateSync() {
    if (_stateQueued) return;
    _stateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _stateQueued = false;
      if (mounted) _syncState();
    });
  }

  void _syncState() => _viewer.update(_renderState());

  void _retry() {
    _loadTimer?.cancel();
    _viewer.removeListener(_viewerChanged);
    _viewer.dispose();
    setState(() {
      _generation++;
      _createViewer();
    });
    _queueStateSync();
  }

  Widget _nativeView(CompanionRenderState initial) {
    final generation = _generation;
    void created(int id) {
      if (!mounted || generation != _generation) return;
      _viewer.update(_renderState());
      unawaited(_viewer.attach(id));
    }

    return KeyedSubtree(
      key: ValueKey('companion-platform-$_generation'),
      child:
          widget.platformViewBuilder?.call(
            context,
            created,
            initial.toNative(),
          ) ??
          AndroidView(
            viewType: 'ai.nimmy.nimmy/companion',
            creationParams: initial.toNative(),
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: created,
          ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _loadTimer?.cancel();
    _viewer.removeListener(_viewerChanged);
    _viewer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    context.watch<CompanionSettingsController>();
    try {
      context.watch<OwnerLockService?>();
    } on ProviderNotFoundException {
      // Standalone previews may omit the app's optional owner lock provider.
    }
    final state = _renderState();
    _queueStateSync();
    final ready = _supported && _viewer.loadState == CompanionLoadState.ready;
    final failed = _viewer.loadState == CompanionLoadState.failed;
    final canInteract = ready && state.active;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Nimmy in 3D',
          style: TextStyle(fontSize: 20, height: 1.15),
        ),
        toolbarHeight: math.max(
          kToolbarHeight,
          MediaQuery.textScalerOf(context).scale(24) * 2 + 8,
        ),
        leading: ModalRoute.of(context)?.canPop == true
            ? null
            : IconButton(
                tooltip: 'Home',
                onPressed: () => context.go('/home'),
                icon: const Icon(Icons.home_outlined),
              ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Your purple AI companion',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Rotate the model or use the camera controls. Opening this view does not start the microphone.',
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: SizedBox(
                      height: math.min(
                        400,
                        math.max(240, constraints.maxWidth - 32),
                      ),
                      child: ColoredBox(
                        color: const Color(0xFF10091B),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_supported && !failed) _nativeView(state),
                            if (!ready)
                              IgnorePointer(
                                child: Image.asset(
                                  _poster,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.auto_awesome,
                                    color: Color(0xFFC4B5FD),
                                    size: 96,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      !_supported
                          ? 'The interactive 3D view is available on Android. Your companion preview is shown here.'
                          : failed
                          ? 'The 3D view could not load. Your companion preview is still available.'
                          : ready
                          ? 'Companion: ${nimmyOrbStatusLabel(controller.orbState)}'
                          : 'Loading the 3D companion…',
                      key: const Key('companion-view-status'),
                    ),
                  ),
                  if (_supported && !ready && !failed) ...[
                    const SizedBox(height: 8),
                    const LinearProgressIndicator(),
                  ],
                  if (_supported && failed) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry 3D view'),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _CameraButton(
                        label: 'Rotate left',
                        icon: Icons.rotate_left,
                        onPressed: canInteract
                            ? () => _viewer.rotate(-20)
                            : null,
                      ),
                      _CameraButton(
                        label: 'Rotate right',
                        icon: Icons.rotate_right,
                        onPressed: canInteract
                            ? () => _viewer.rotate(20)
                            : null,
                      ),
                      _CameraButton(
                        label: 'Zoom in',
                        icon: Icons.add,
                        onPressed: canInteract
                            ? () => _viewer.zoom(0.15)
                            : null,
                      ),
                      _CameraButton(
                        label: 'Zoom out',
                        icon: Icons.remove,
                        onPressed: canInteract
                            ? () => _viewer.zoom(-0.15)
                            : null,
                      ),
                      _CameraButton(
                        label: 'Reset view',
                        icon: Icons.center_focus_strong,
                        onPressed: canInteract ? _viewer.resetView : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'This model has a fixed expression. Motion preferences and reduced motion control its movement; camera controls stay separate.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CameraButton extends StatelessWidget {
  const _CameraButton({
    required this.label,
    required this.icon,
    this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}
