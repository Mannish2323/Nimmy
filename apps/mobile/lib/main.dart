import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/bootstrap/app_bootstrap.dart';
import 'core/config/app_config.dart';
import 'core/logging/nimmy_logger.dart';
import 'core/router/app_router.dart';
import 'core/state/companion_settings_controller.dart';
import 'core/state/nimmy_controller.dart';
import 'core/theme/jadugar_theme.dart';
import 'features/auth/owner_lock_gate.dart';
import 'features/nimmy_orb/aurora_bloom_orb.dart' show NimmyStartupJelly;
import 'services/auth/auth_service.dart';
import 'services/auth/owner_lock_service.dart';
import 'services/permissions/permission_service.dart';
import 'services/voice/livekit_voice_service.dart';
import 'services/voice/voice_preference_store.dart';
import 'services/voice/voice_service.dart';
import 'services/voice/wake_word_service.dart';
import 'services/voice/wake_activation_scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: JadugarColors.creamPaper,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const NimmyApplication());
}

Future<void> _suspendPrivateInteraction(AppBootstrap bootstrap) async {
  bootstrap.controller.cancelActiveInteraction();
  final voice = bootstrap.voiceService;
  if (voice is LiveKitVoiceService) {
    try {
      await voice.endSession();
    } catch (_) {
      NimmyLogger.warn(
        'Private voice disconnect could not be confirmed.',
        category: LogCategory.voice,
      );
    }
    return;
  }
  for (final stop in <Future<void> Function()>[
    voice.cancelListening,
    () async {
      await voice.stopSpeaking();
    },
  ]) {
    try {
      await stop();
    } catch (_) {
      NimmyLogger.warn(
        'Private voice cleanup could not be confirmed.',
        category: LogCategory.voice,
      );
    }
  }
}

class NimmyApplication extends StatefulWidget {
  const NimmyApplication({super.key});
  @override
  State<NimmyApplication> createState() => _NimmyApplicationState();
}

class _NimmyApplicationState extends State<NimmyApplication> {
  AppBootstrap? _bootstrap;
  AuthService? _auth;
  String? _error;
  bool _loading = true, _disposed = false;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final next = await AppBootstrap.create(existingAuth: _auth);
      if (_disposed) {
        await next.closeOwnerSession(revokeReminders: false);
        return;
      }
      _auth ??= next.authService;
      _auth!.removeListener(_identityChanged);
      _auth!.addListener(_identityChanged);
      if (_auth!.currentUser.id != next.ownerId) {
        await next.closeOwnerSession();
        return await _load();
      }
      setState(() {
        _bootstrap = next;
        _error = null;
        _loading = false;
      });
    } catch (_) {
      if (!_disposed) {
        setState(() {
          _loading = false;
          _error = 'Nimmy could not open protected local data. Existing data has not been reset. Restore the original app data/key or retry.';
        });
      }
    }
  }

  void _identityChanged() {
    final current = _bootstrap;
    if (current != null && _auth!.state is AuthLoading) {
      unawaited(_suspendPrivateInteraction(current));
      return;
    }
    if (_loading ||
        current == null ||
        (_auth!.currentUser.id == current.ownerId &&
            !current.reminderSessionClosed)) {
      return;
    }
    current.controller.invalidateOwnerSession();
    setState(() {
      _loading = true;
      _bootstrap = null;
    });
    unawaited(() async {
      try {
        await current.closeOwnerSession();
        if (!_disposed) await _load();
      } catch (_) {
        if (!_disposed) {
          setState(() {
            _loading = false;
            _error = 'The previous owner session could not close cleanly. Private data stays hidden. Retry opening Nimmy.';
          });
        }
      }
    }());
  }

  @override
  void dispose() {
    _disposed = true;
    _auth?.removeListener(_identityChanged);
    final current = _bootstrap;
    if (current != null) {
      // Closing the app is not an account transition. Already accepted alarms
      // remain owner-bound and may deliver while Flutter is not running.
      unawaited(
        current
            .closeOwnerSession(revokeReminders: false)
            .catchError((Object _) {}),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = _bootstrap;
    if (!_loading && current != null) {
      return NimmyApp(key: ValueKey(current.ownerId), bootstrap: current);
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        backgroundColor: const Color(0xFF131124),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: _loading
                ? const NimmyStartupJelly()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.lock_outline, size: 48),
                      const SizedBox(height: 20),
                      Text(
                        _error ?? 'Could not open Nimmy.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () {
                          setState(() {
                            _loading = true;
                            _error = null;
                          });
                          unawaited(_load());
                        },
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class NimmyApp extends StatelessWidget {
  const NimmyApp({super.key, required this.bootstrap});
  final AppBootstrap bootstrap;
  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider<AppConfig>.value(value: bootstrap.config),
      ChangeNotifierProvider<NimmyController>.value(
        value: bootstrap.controller,
      ),
      ChangeNotifierProvider<AuthService>.value(value: bootstrap.authService),
      Provider<VoiceGateway>.value(value: bootstrap.voiceService),
      Provider<PermissionService>.value(value: bootstrap.permissionService),
      ChangeNotifierProvider<OwnerLockService?>.value(
        value: bootstrap.ownerLock,
      ),
      Provider<VoicePreferenceStore?>.value(value: bootstrap.voicePreferences),
      ChangeNotifierProvider<WakeWordService>.value(
        value: bootstrap.wakeWordService,
      ),
      ChangeNotifierProvider<CompanionSettingsController>.value(
        value: bootstrap.companionSettings,
      ),
    ],
    child: MaterialApp.router(
      title: 'Nimmy',
      debugShowCheckedModeBanner: false,
      theme: JadugarTheme.magicalTheme,
      routerConfig: NimmyRouter.router,
      builder: (context, child) {
        final lock = bootstrap.ownerLock;
        final routed = child ?? const SizedBox.shrink();
        return WakeActivationScope(
          key: ObjectKey(bootstrap.wakeWordService),
          wake: bootstrap.wakeWordService,
          controller: bootstrap.controller,
          ownerLock: lock,
          voice: bootstrap.voiceService,
          router: NimmyRouter.router,
          child: lock == null
              ? routed
              : OwnerLockGate(
                  service: lock,
                  onLock: () {
                    unawaited(_suspendPrivateInteraction(bootstrap));
                  },
                  child: routed,
                ),
        );
      },
    ),
  );
}
