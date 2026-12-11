import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase/supabase.dart';
import 'package:uuid/uuid.dart';

import '../../services/ai/intent_parser.dart';
import '../../services/ai/personal_ai_connection.dart';
import '../../services/auth/auth_service.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/notifications/notification_service.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/storage/cloud_sync_unavailable_exception.dart';
import '../../services/storage/hive_nimmy_repository.dart';
import '../../services/tools/tool_registry.dart';
import '../../services/voice/voice_gateway_factory.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../services/voice/voice_preference_store.dart';
import '../native/nimmy_wake_word_platform.dart';
import '../config/app_config.dart';
import '../network/api_client.dart';
import '../state/companion_settings_controller.dart';
import '../state/nimmy_controller.dart';

class AppBootstrap {
  AppBootstrap({
    required this.config,
    required this.controller,
    required this.voiceService,
    required this.permissionService,
    required this.authService,
    WakeWordService? wakeWordService,
    CompanionSettingsController? companionSettings,
    this.startupWarning,
    this.ownerId = 'local-user',
    this.ownerLock,
    this.voicePreferences,
    HiveNimmyRepository? ownedRepository,
  }) : wakeWordService =
           wakeWordService ??
           WakeWordService(platform: NimmyNativeWakeWordPlatform()),
       companionSettings = companionSettings ?? CompanionSettingsController(),
       _ownedRepository = ownedRepository;
  final AppConfig config;
  final NimmyController controller;
  final VoiceGateway voiceService;
  final PermissionService permissionService;
  final AuthService authService;
  final WakeWordService wakeWordService;
  final CompanionSettingsController companionSettings;
  final String? startupWarning;
  final String ownerId;
  final OwnerLockService? ownerLock;
  final VoicePreferenceStore? voicePreferences;
  final HiveNimmyRepository? _ownedRepository;

  static Future<AppBootstrap> create({AuthService? existingAuth}) async {
    final config = AppConfig.fromEnvironment();
    SupabaseClient? client;
    if (existingAuth == null && config.hasSupabaseConfiguration) {
      client = SupabaseClient(config.supabaseUrl, config.supabaseAnonKey);
    }
    final auth = existingAuth ?? AuthService(client: client);
    if (existingAuth == null) await auth.initialize();
    final owner = auth.currentUser.id;
    // Legacy device records remain with the local profile, never a new account.
    if (owner != 'local-user') {
      final legacyVault = HiveNimmyRepository.encrypted(ownerId: 'local-user');
      await legacyVault.initialize();
      await legacyVault.close();
    }
    final repository = HiveNimmyRepository.encrypted(ownerId: owner);
    await repository
        .initialize(); // Key loss/migration failure is a blocking error.
    try {
      final companion = CompanionSettingsController();
      await companion.initialize();
      final scheduler = NativeReminderScheduler(
        configuredTimezone: config.defaultTimezone,
        alertsEnabled: () => companion.config.reminderAlertsEnabled,
      );
      await scheduler.initialize();
      final timezone = scheduler.timezone == 'UTC'
          ? config.defaultTimezone
          : scheduler.timezone;
      final registry = ToolRegistry(
        repository: repository,
        reminderScheduler: scheduler,
        userId: owner,
      );
      const secure = FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true),
      );
      String deviceId;
      try {
        deviceId = (await secure.read(key: 'nimmy_voice_device_id')) ?? '';
        if (deviceId.isEmpty) {
          deviceId = const Uuid().v4();
          await secure.write(key: 'nimmy_voice_device_id', value: deviceId);
        }
      } catch (_) {
        deviceId = const Uuid().v4();
      }
      NimmyApiClient? apiClient;
      String? aiConfigurationWarning;
      if (config.aiBaseUrl.trim().isNotEmpty) {
        try {
          if (!config.hasSecureAiEndpoint ||
              !config.hasSupabaseConfiguration ||
              !config.hasSupportedAiGatewayMode) {
            throw const NimmyApiException('Invalid cloud configuration.');
          }
          apiClient = NimmyApiClient(
            baseUrl: config.aiBaseUrl.trim(),
            chatOnly: config.usesChatOnlyGateway,
            useStreaming: config.usesFullStreamingGateway,
          );
        } on NimmyApiException {
          aiConfigurationWarning = 'Cloud AI configuration is invalid. Local tools remain available.';
        }
      }
      final controller = NimmyController(
        repository: repository,
        intentParser: NimmyIntentParser(timezone: timezone),
        toolRegistry: registry,
        apiClient: apiClient,
        accessTokenProvider: () =>
            auth.isAuthenticated && auth.currentUser.id == owner
                ? auth.accessToken
                : null,
        deviceId: deviceId,
        timezone: timezone,
        cloudConfigured: false,
        chatOnlyGateway: config.usesChatOnlyGateway,
        personalAi: PersonalAiConnection(
          ownerId: owner,
          ownerActive: () => auth.currentUser.id == owner,
          storage: secure,
        ),
      );
      await controller.initialize();
      final wake = WakeWordService(platform: NimmyNativeWakeWordPlatform());
      await wake.initialize();
      final preferences = VoicePreferenceStore(ownerId: owner);
      try {
        wake.restoreOptIn(await preferences.readWakeOptIn());
      } catch (_) {
        wake.restoreOptIn(false);
      }
      final voice = await createVoiceGateway(config: config, authService: auth);
      final startupWarnings = <String>[
        if (aiConfigurationWarning != null) aiConfigurationWarning,
        if (config.hasSupabaseConfiguration)
          CloudSyncUnavailableException.message,
      ];
      return AppBootstrap(
        config: config,
        controller: controller,
        voiceService: voice,
        permissionService: PermissionService(),
        authService: auth,
        wakeWordService: wake,
        companionSettings: companion,
        ownerId: owner,
        ownerLock: OwnerLockService(),
        voicePreferences: preferences,
        ownedRepository: repository,
        startupWarning: startupWarnings.isEmpty
            ? null
            : startupWarnings.join(' '),
      );
    } catch (_) {
      await repository.close();
      rethrow;
    }
  }

  Future<void> closeOwnerSession() async {
    controller.invalidateOwnerSession();
    await ownerLock?.lock();
    var failed = false;
    for (final close in <Future<void> Function()>[
      () async {
        await voiceService.stopSpeaking();
      },
      voiceService.cancelListening,
      voiceService.shutdown,
      () async {
        await wakeWordService.disable();
      },
      companionSettings.stopSystemOverlay,
    ]) {
      try {
        await close();
      } catch (_) {
        failed = true;
      }
    }
    wakeWordService.dispose();
    companionSettings.dispose();
    ownerLock?.dispose();
    controller.dispose();
    await _ownedRepository?.close();
    if (failed) throw StateError('Owner session cleanup failed.');
  }
}
