import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

class OwnerStorageUnavailable implements Exception {
  const OwnerStorageUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class OwnerKeyStore {
  Future<List<int>?> read(String namespace);
  Future<void> write(String namespace, List<int> key);
}

class SecureOwnerKeyStore implements OwnerKeyStore {
  const SecureOwnerKeyStore();
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  String _key(String namespace) => 'nimmy_data_key_v2_$namespace';
  @override
  Future<List<int>?> read(String namespace) async {
    final value = await _storage.read(key: _key(namespace));
    if (value == null) return null;
    try {
      final bytes = base64Decode(value);
      if (bytes.length != 32) throw const FormatException();
      return bytes;
    } catch (_) {
      throw const OwnerStorageUnavailable(
        'Protected data key is invalid. Existing data was not reset.',
      );
    }
  }

  @override
  Future<void> write(String namespace, List<int> key) =>
      _storage.write(key: _key(namespace), value: base64Encode(key));
}

Future<List<int>> loadOwnerKey({
  required String namespace,
  required OwnerKeyStore store,
  required bool encryptedDataExists,
}) async {
  final existing = await store.read(namespace);
  if (existing != null) {
    if (existing.length != 32) {
      throw const OwnerStorageUnavailable('Protected data key is invalid.');
    }
    return existing;
  }
  if (encryptedDataExists) {
    throw const OwnerStorageUnavailable(
      'Protected data key is missing. Restore the original key; existing data was not reset.',
    );
  }
  final key = Hive.generateSecureKey();
  await store.write(namespace, key);
  final saved = await store.read(namespace);
  if (saved == null ||
      saved.length != key.length ||
      List.generate(
        key.length,
        (i) => saved[i] == key[i],
      ).any((same) => !same)) {
    throw const OwnerStorageUnavailable('Could not protect the new data key.');
  }
  return key;
}
