import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_config.dart';
import '../auth/auth_service.dart';
import 'livekit_voice_service.dart';
import 'voice_service.dart';
import 'voice_token_client.dart';

const _deviceIdKey = 'nimmy_voice_device_id';

/// Selects the voice transport for this build.
///
/// `NIMMY_VOICE_TRANSPORT=device` (default) keeps the on-device STT + native
/// TTS path. `livekit` uses a LiveKit Cloud room plus the voice agent service.
Future<VoiceGateway> createVoiceGateway({
  required AppConfig config,
  required AuthService authService,
  FlutterSecureStorage? secureStorage,
  bool requestCloudVoice = false,
}) async {
  if (!requestCloudVoice && !config.usesLiveKitVoice) {
    return VoiceService();
  }

  final storage =
      secureStorage ??
      const FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true),
      );

  String deviceId;
  try {
    final stored = await storage.read(key: _deviceIdKey);
    if (stored != null && stored.isNotEmpty) {
      deviceId = stored;
    } else {
      deviceId = const Uuid().v4();
      await storage.write(key: _deviceIdKey, value: deviceId);
    }
  } catch (_) {
    // Local-only installs still get an ephemeral identity for this session.
    deviceId = const Uuid().v4();
  }

  return LiveKitVoiceService(
    tokenSource: VoiceTokenClient(
      baseUrl: config.aiBaseUrl,
      accessTokenProvider: () async => authService.accessToken,
      deviceIdProvider: () async => deviceId,
    ),
  );
}
