import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/bootstrap/app_bootstrap.dart';
import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/state/companion_settings_controller.dart';
import 'core/state/nimmy_controller.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/jadugar_theme.dart';
import 'services/auth/auth_service.dart';
import 'services/permissions/permission_service.dart';
import 'services/voice/voice_service.dart';
import 'services/voice/wake_word_service.dart';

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

  final bootstrap = await AppBootstrap.create();
  runApp(NimmyApp(bootstrap: bootstrap));
}

class NimmyApp extends StatelessWidget {
  const NimmyApp({super.key, required this.bootstrap});

  final AppBootstrap bootstrap;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppConfig>.value(value: bootstrap.config),
        ChangeNotifierProvider<NimmyController>.value(
          value: bootstrap.controller,
        ),
        ChangeNotifierProvider<AuthService>.value(
          value: bootstrap.authService,
        ),
        Provider<VoiceGateway>(create: (_) => bootstrap.voiceService,
          dispose: (_, voice) { voice.shutdown(); }),
        Provider<PermissionService>.value(value: bootstrap.permissionService),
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
      ),
    );
  }
}
