import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase/supabase.dart';
import 'package:uuid/uuid.dart';

import '../../services/ai/intent_parser.dart';
import '../../services/auth/auth_service.dart';
import '../../services/notifications/notification_service.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/storage/cloud_sync_unavailable_exception.dart';
import '../../services/storage/hive_nimmy_repository.dart';
import '../../services/storage/in_memory_nimmy_repository.dart';
import '../../services/storage/nimmy_repository.dart';
import '../../services/tools/tool_registry.dart';
import '../../services/voice/voice_gateway_factory.dart';
import '../../services/voice/voice_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../native/nimmy_wake_word_platform.dart';
import '../config/app_config.dart';
import '../logging/nimmy_logger.dart';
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
  }) : wakeWordService =
           wakeWordService ??
           WakeWordService(platform: NimmyNativeWakeWordPlatform()),
       companionSettings = companionSettings ?? CompanionSettingsController();

  final AppConfig config;
  final NimmyController controller;
  final VoiceGateway voiceService;
  final PermissionService permissionService;
  final AuthService authService;
  final WakeWordService wakeWordService;
  final CompanionSettingsController companionSettings;
  final String? startupWarning;

  static Future<AppBootstrap> create() async {
    NimmyLogger.info(
      'Starting Nimmy AppBootstrap...',
      category: LogCategory.system,
    );
    final config = AppConfig.fromEnvironment();
    NimmyRepository localRepository = HiveNimmyRepository();
    String? warning;
    try {
      await localRepository.initialize();
      NimmyLogger.info(
        'Local Hive repository initialized successfully',
        category: LogCategory.database,
      );
    } catch (e) {
      NimmyLogger.warn(
        'Local persistence unavailable, falling back to in-memory',
        category: LogCategory.database,
        error: e,
      );
      localRepository = InMemoryNimmyRepository();
      await localRepository.initialize();
      warning =
          'Local persistence is unavailable. Data will last for this session only.';
    }

    SupabaseClient? client;
    if (config.hasSupabaseConfiguration) {
      try {
        client = SupabaseClient(
          config.supabaseUrl,
          config.supabaseAnonKey,
        );
      } catch (e) {
        NimmyLogger.warn('SupabaseClient initialization failed', category: LogCategory.sync, error: e);
      }
    }

    final authService = AuthService(client: client);
    await authService.initialize();

    // Authentication is still available to the AI API. Repository sync stays
    // disabled until durable mutations, version checks, and deletion replay
    // are implemented. Do not initialize a remote repository on sign-in.
    final repository = localRepository;
    const cloudConfigured = false;
    const userId = 'local-user';
    if (client != null) {
      warning ??= CloudSyncUnavailableException.message;
    }
    NimmyLogger.info(
      'Using local repository; cloud synchronization is paused',
      category: LogCategory.sync,
    );

    ReminderScheduler scheduler = NativeReminderScheduler(
      configuredTimezone: config.defaultTimezone,
    );
    try {
      await scheduler.initialize();
      NimmyLogger.info(
        'Native reminder scheduler initialized',
        category: LogCategory.system,
      );
    } catch (e) {
      scheduler = NoopReminderScheduler();
      await scheduler.initialize();
      warning ??=
          'Notifications are unavailable. Reminders can still be saved locally.';
      NimmyLogger.warn(
        'Notification scheduler fallback to Noop',
        category: LogCategory.system,
        error: e,
      );
    }

    final timezone = scheduler.timezone == 'UTC'
        ? config.defaultTimezone
        : scheduler.timezone;
    final parser = NimmyIntentParser(timezone: timezone);
    final toolRegistry = ToolRegistry(
      repository: repository,
      reminderScheduler: scheduler,
      userId: userId,
    );

    const secureStorage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true),
    );
    var deviceId = '';
    try {
      deviceId = (await secureStorage.read(key: 'nimmy_voice_device_id')) ?? '';
      if (deviceId.isEmpty) {
        deviceId = const Uuid().v4();
        await secureStorage.write(key: 'nimmy_voice_device_id', value: deviceId);
      }
    } catch (_) {
      deviceId = const Uuid().v4();
    }

    final apiClient = config.aiBaseUrl.trim().isNotEmpty
        ? NimmyApiClient(baseUrl: config.aiBaseUrl.trim())
        : null;

    final controller = NimmyController(
      repository: repository,
      intentParser: parser,
      toolRegistry: toolRegistry,
      apiClient: apiClient,
      accessTokenProvider: () => authService.accessToken,
      deviceId: deviceId,
      timezone: timezone,
      cloudConfigured: cloudConfigured,
    );
    await controller.initialize();

    // Auth changes affect the token provider above, not the local repository.
    // Local data is currently device-scoped; account isolation is a separate
    // migration gate before cloud synchronization can be enabled again.

    NimmyLogger.info(
      'AppBootstrap complete',
      category: LogCategory.system,
      context: {
        'cloudConfigured': cloudConfigured,
        'hasWarning': warning != null,
      },
    );

    final wakeWordService = WakeWordService(
      platform: NimmyNativeWakeWordPlatform(),
    );
    await wakeWordService.initialize();

    final companionSettings = CompanionSettingsController();
    await companionSettings.initialize();

    final voiceService = await createVoiceGateway(
      config: config,
      authService: authService,
    );

    return AppBootstrap(
      config: config,
      controller: controller,
      voiceService: voiceService,
      permissionService: PermissionService(),
      authService: authService,
      wakeWordService: wakeWordService,
      companionSettings: companionSettings,
      startupWarning: warning,
    );
  }
}
