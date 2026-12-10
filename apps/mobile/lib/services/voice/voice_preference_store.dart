import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class VoicePreferenceStore {
  VoicePreferenceStore({required this.ownerId});
  final String ownerId;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  String get _key => 'nimmy_wake_opt_in_v1_$ownerId';
  Future<bool> readWakeOptIn() async =>
      await _storage.read(key: _key) == 'true';
  Future<void> writeWakeOptIn(bool value) =>
      _storage.write(key: _key, value: value.toString());
}
