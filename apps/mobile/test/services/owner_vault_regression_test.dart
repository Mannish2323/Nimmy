import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:nimmy/models/memory.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/services/storage/hive_nimmy_repository.dart';
import 'package:nimmy/services/storage/owner_key_store.dart';

/// Fake secure-storage boundary, real keys/ciphers, files, repository and Hive.
/// This fixture does not claim to exercise Android Keystore.
class _KeyStore implements OwnerKeyStore {
  final values = <String, List<int>>{};
  int writes = 0;
  bool discardWrites = false;

  @override
  Future<List<int>?> read(String namespace) async {
    final value = values[namespace];
    return value == null ? null : List<int>.from(value);
  }

  @override
  Future<void> write(String namespace, List<int> key) async {
    writes++;
    if (!discardWrites) values[namespace] = List<int>.from(key);
  }
}

NimmyMemory _memory(
  String owner,
  String content, {
  String id = 'same-record-id',
}) => NimmyMemory(
  id: id,
  userId: owner,
  requestId: 'request-$id',
  content: content,
  category: MemoryCategory.note,
  importance: MemoryImportance.normal,
  source: InteractionSource.text,
  createdAt: DateTime.utc(2026, 12, 10),
  updatedAt: DateTime.utc(2026, 12, 10),
);

// File names are used only to seed interrupted-migration fixtures and inspect
// bytes. User-data assertions go through the real repository or reopened boxes.
String _memoryBox(HiveNimmyRepository repo) =>
    'nimmy_${repo.namespace}_memories_v1_encrypted_v2';
String _journalBox(HiveNimmyRepository repo) =>
    'nimmy_${repo.namespace}_migration_v2';
const _legacyMemoryBox = 'nimmy_memories_v1';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Directory directory;
  late _KeyStore keys;

  setUp(() async {
    await Hive.close();
    directory = await Directory.systemTemp.createTemp(
      'nimmy-owner-vault-test-',
    );
    keys = _KeyStore();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (
      call,
    ) async {
      if (call.method == 'getApplicationDocumentsDirectory' ||
          call.method == 'getApplicationSupportDirectory' ||
          call.method == 'getTemporaryDirectory') {
        return directory.path;
      }
      throw MissingPluginException('Unexpected path method: ${call.method}');
    });
    expect(
      (await getApplicationDocumentsDirectory()).path,
      directory.path,
      reason:
          'The path-provider fixture must resolve before Hive writes any files.',
    );
    await Hive.initFlutter();
  });

  tearDown(() async {
    await Hive.close();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(secure, null);
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'owners with identical record IDs stay isolated across close and reopen',
    () async {
      final alice = HiveNimmyRepository.encrypted(
        ownerId: 'owner-alice',
        keyStore: keys,
      );
      await alice.initialize();
      await alice.saveMemory(_memory('owner-alice', 'Alice private record'));
      await alice.close();

      final bob = HiveNimmyRepository.encrypted(
        ownerId: 'owner-bob',
        keyStore: keys,
      );
      await bob.initialize();
      expect(await bob.listMemories(), isEmpty);
      await bob.saveMemory(_memory('owner-bob', 'Bob independent record'));
      await bob.close();

      final aliceAgain = HiveNimmyRepository.encrypted(
        ownerId: 'owner-alice',
        keyStore: keys,
      );
      await aliceAgain.initialize();
      expect(
        (await aliceAgain.listMemories()).single.content,
        'Alice private record',
      );
      await aliceAgain.close();
      final bobAgain = HiveNimmyRepository.encrypted(
        ownerId: 'owner-bob',
        keyStore: keys,
      );
      await bobAgain.initialize();
      expect(
        (await bobAgain.listMemories()).single.content,
        'Bob independent record',
      );
      await bobAgain.close();
    },
  );

  test(
    'encrypted vault persists but does not store the known private marker in plaintext',
    () async {
      const marker = 'NIMMY_PRIVATE_NOTE_9b3682784c9340189aa0e4c882d40b2d';
      final repo = HiveNimmyRepository.encrypted(
        ownerId: 'owner-encryption',
        keyStore: keys,
      );
      await repo.initialize();
      await repo.saveMemory(_memory('owner-encryption', marker));
      await repo.close();
      final files = await directory
          .list(recursive: true)
          .where((e) => e is File && e.path.endsWith('.hive'))
          .cast<File>()
          .toList();
      expect(files, isNotEmpty);
      for (final file in files) {
        final bytes = await file.readAsBytes();
        expect(
          String.fromCharCodes(bytes).contains(marker),
          isFalse,
          reason:
              'Private content must not appear as plaintext in ${file.path}.',
        );
      }
      final reopened = HiveNimmyRepository.encrypted(
        ownerId: 'owner-encryption',
        keyStore: keys,
      );
      await reopened.initialize();
      expect((await reopened.listMemories()).single.content, marker);
      await reopened.close();
    },
  );

  for (final caseName in ['missing', 'invalid-length']) {
    test(
      '$caseName key fails without overwriting or regenerating existing vault data',
      () async {
        final repo = HiveNimmyRepository.encrypted(
          ownerId: 'owner-key-loss',
          keyStore: keys,
        );
        await repo.initialize();
        await repo.saveMemory(
          _memory('owner-key-loss', 'Must survive key recovery'),
        );
        await repo.close();
        final originalKey = List<int>.from(keys.values[repo.namespace]!);
        final memoryFile = File('${directory.path}/${_memoryBox(repo)}.hive');
        final before = await memoryFile.readAsBytes();
        final writesBefore = keys.writes;
        if (caseName == 'missing') {
          keys.values.remove(repo.namespace);
        } else {
          keys.values[repo.namespace] = List<int>.filled(31, 7);
        }
        final failed = HiveNimmyRepository.encrypted(
          ownerId: 'owner-key-loss',
          keyStore: keys,
        );
        await expectLater(
          failed.initialize(),
          throwsA(isA<OwnerStorageUnavailable>()),
        );
        expect(
          keys.writes,
          writesBefore,
          reason: 'A missing/bad existing key must not be silently replaced.',
        );
        expect(await memoryFile.readAsBytes(), orderedEquals(before));
        keys.values[repo.namespace] = originalKey;
        final recovered = HiveNimmyRepository.encrypted(
          ownerId: 'owner-key-loss',
          keyStore: keys,
        );
        await recovered.initialize();
        expect(
          (await recovered.listMemories()).single.content,
          'Must survive key recovery',
        );
        await recovered.close();
      },
    );
  }

  test(
    'a wrong 32-byte key must not silently truncate or replace a vault',
    () async {
      final repo = HiveNimmyRepository.encrypted(
        ownerId: 'owner-wrong-key',
        keyStore: keys,
      );
      await repo.initialize();
      await repo.saveMemory(
        _memory('owner-wrong-key', 'Record must survive a wrong-key restore'),
      );
      await repo.close();
      final originalKey = List<int>.from(keys.values[repo.namespace]!);
      final wrongKey = List<int>.from(originalKey)..[0] = originalKey[0] ^ 0xff;
      final memoryFile = File('${directory.path}/${_memoryBox(repo)}.hive');
      final before = await memoryFile.readAsBytes();
      keys.values[repo.namespace] = wrongKey;
      final failed = HiveNimmyRepository.encrypted(
        ownerId: 'owner-wrong-key',
        keyStore: keys,
      );
      Object? rejection;
      try {
        await failed.initialize();
      } catch (error) {
        rejection = error;
      } finally {
        await failed.close();
      }
      expect(
        await memoryFile.readAsBytes(),
        orderedEquals(before),
        reason: 'A wrong key must not trigger destructive crash recovery.',
      );
      expect(
        rejection,
        isA<OwnerStorageUnavailable>(),
        reason: 'Wrong-key open must expose one handled storage failure.',
      );
      keys.values[repo.namespace] = originalKey;
      final recovered = HiveNimmyRepository.encrypted(
        ownerId: 'owner-wrong-key',
        keyStore: keys,
      );
      await recovered.initialize();
      expect(
        (await recovered.listMemories()).single.content,
        'Record must survive a wrong-key restore',
      );
      await recovered.close();
    },
  );

  test(
    'unpersisted new key fails before an encrypted data file is created',
    () async {
      keys.discardWrites = true;
      final repo = HiveNimmyRepository.encrypted(
        ownerId: 'owner-no-keystore',
        keyStore: keys,
      );
      await expectLater(
        repo.initialize(),
        throwsA(isA<OwnerStorageUnavailable>()),
      );
      final files = await directory
          .list(recursive: true)
          .where((e) => e.path.endsWith('.hive'))
          .toList();
      expect(files, isEmpty);
    },
  );

  test(
    'secure-key adapter rejects corrupt encoding and unsupported key lengths',
    () async {
      for (final raw in [
        '%%%not-base64%%%',
        base64Encode(List<int>.filled(31, 3)),
        base64Encode(List<int>.filled(33, 3)),
      ]) {
        binding.defaultBinaryMessenger.setMockMethodCallHandler(secure, (
          call,
        ) async {
          if (call.method == 'read') return raw;
          throw MissingPluginException(
            'Unexpected secure-store method: ${call.method}',
          );
        });
        await expectLater(
          const SecureOwnerKeyStore().read('test-namespace'),
          throwsA(isA<OwnerStorageUnavailable>()),
        );
      }
    },
  );

  test(
    'legacy data migrates only to the local owner and survives a fresh reopen',
    () async {
      final legacy = HiveNimmyRepository();
      await legacy.initialize();
      await legacy.saveMemory(
        _memory('local-user', 'Original local profile note'),
      );
      await legacy.close();
      expect(await Hive.boxExists(_legacyMemoryBox), isTrue);

      final cloudOwner = HiveNimmyRepository.encrypted(
        ownerId: 'signed-in-account',
        keyStore: keys,
      );
      await cloudOwner.initialize();
      expect(await cloudOwner.listMemories(), isEmpty);
      expect(await Hive.boxExists(_legacyMemoryBox), isTrue);
      await cloudOwner.close();

      final local = HiveNimmyRepository.encrypted(
        ownerId: 'local-user',
        keyStore: keys,
      );
      await local.initialize();
      expect(
        (await local.listMemories()).single.content,
        'Original local profile note',
      );
      await local.close();
      expect(await Hive.boxExists(_legacyMemoryBox), isFalse);
      final reopened = HiveNimmyRepository.encrypted(
        ownerId: 'local-user',
        keyStore: keys,
      );
      await reopened.initialize();
      expect(
        (await reopened.listMemories()).single.content,
        'Original local profile note',
      );
      await reopened.close();
    },
  );

  test(
    'a conflicting migration destination preserves both original and destination values',
    () async {
      final original = _memory('local-user', 'Unmigrated original');
      final destinationValue = jsonEncode(
        original.copyWith(content: 'Different destination edit').toJson(),
      );
      final legacy = HiveNimmyRepository();
      await legacy.initialize();
      await legacy.saveMemory(original);
      await legacy.close();
      final local = HiveNimmyRepository.encrypted(
        ownerId: 'local-user',
        keyStore: keys,
      );
      final key = Hive.generateSecureKey();
      keys.values[local.namespace] = key;
      final destination = await Hive.openBox<String>(
        _memoryBox(local),
        encryptionCipher: HiveAesCipher(key),
      );
      await destination.put(original.id, destinationValue);
      await destination.close();

      await expectLater(
        local.initialize(),
        throwsA(isA<OwnerStorageUnavailable>()),
      );
      expect(await Hive.boxExists(_legacyMemoryBox), isTrue);
      final originalAgain = await Hive.openBox<String>(_legacyMemoryBox);
      expect(
        jsonDecode(originalAgain.get(original.id)!)['content'],
        'Unmigrated original',
      );
      await originalAgain.close();
      final destinationAgain = await Hive.openBox<String>(
        _memoryBox(local),
        encryptionCipher: HiveAesCipher(key),
      );
      expect(destinationAgain.get(original.id), destinationValue);
      await destinationAgain.close();
    },
  );

  test(
    'wrong-key encrypted journal rejects migration without truncating the journal or deleting legacy data',
    () async {
      final original = _memory(
        'local-user',
        'Legacy copy survives mismatched journal restore',
      );
      final legacy = HiveNimmyRepository();
      await legacy.initialize();
      await legacy.saveMemory(original);
      await legacy.close();
      final local = HiveNimmyRepository.encrypted(
        ownerId: 'local-user',
        keyStore: keys,
      );
      final dataKey = Hive.generateSecureKey();
      final journalKey = List<int>.from(dataKey)..[0] = dataKey[0] ^ 0xff;
      keys.values[local.namespace] = dataKey;
      final destination = await Hive.openBox<String>(
        _memoryBox(local),
        encryptionCipher: HiveAesCipher(dataKey),
      );
      await destination.put(original.id, jsonEncode(original.toJson()));
      await destination.close();
      final journal = await Hive.openBox<String>(
        _journalBox(local),
        encryptionCipher: HiveAesCipher(journalKey),
      );
      await journal.put(_legacyMemoryBox, 'verified');
      await journal.close();

      final journalFile = File('${directory.path}/${_journalBox(local)}.hive');
      final legacyFile = File('${directory.path}/$_legacyMemoryBox.hive');
      final journalBefore = await journalFile.readAsBytes();
      final legacyBefore = await legacyFile.readAsBytes();
      Object? rejection;
      try {
        await local.initialize();
      } catch (error) {
        rejection = error;
      } finally {
        await local.close();
      }
      expect(
        await journalFile.readAsBytes(),
        orderedEquals(journalBefore),
        reason:
            'A mismatched journal key must not truncate the migration journal.',
      );
      expect(
        rejection,
        isA<OwnerStorageUnavailable>(),
        reason:
            'Wrong-key journal open must expose one handled storage failure.',
      );
      expect(await Hive.boxExists(_legacyMemoryBox), isTrue);
      expect(await legacyFile.readAsBytes(), orderedEquals(legacyBefore));
      final journalAgain = await Hive.openBox<String>(
        _journalBox(local),
        encryptionCipher: HiveAesCipher(journalKey),
      );
      expect(journalAgain.get(_legacyMemoryBox), 'verified');
      await journalAgain.close();
      final originalAgain = await Hive.openBox<String>(_legacyMemoryBox);
      expect(
        jsonDecode(originalAgain.get(original.id)!)['content'],
        original.content,
      );
      await originalAgain.close();
    },
  );

  for (final restoreState in ['missing', 'changed']) {
    test(
      'verified journal with $restoreState restored destination cannot delete the legacy original',
      () async {
        final original = _memory('local-user', 'Last intact legacy copy');
        final legacy = HiveNimmyRepository();
        await legacy.initialize();
        await legacy.saveMemory(original);
        await legacy.close();
        final local = HiveNimmyRepository.encrypted(
          ownerId: 'local-user',
          keyStore: keys,
        );
        final key = Hive.generateSecureKey();
        keys.values[local.namespace] = key;
        final destinationValue = restoreState == 'changed'
            ? jsonEncode(
                original
                    .copyWith(content: 'Restored inconsistent destination')
                    .toJson(),
              )
            : null;
        final destination = await Hive.openBox<String>(
          _memoryBox(local),
          encryptionCipher: HiveAesCipher(key),
        );
        if (destinationValue != null) {
          await destination.put(original.id, destinationValue);
        }
        await destination.close();
        final journal = await Hive.openBox<String>(
          _journalBox(local),
          encryptionCipher: HiveAesCipher(key),
        );
        await journal.put(_legacyMemoryBox, 'verified');
        await journal.close();

        await expectLater(
          local.initialize(),
          throwsA(isA<OwnerStorageUnavailable>()),
        );
        expect(await Hive.boxExists(_legacyMemoryBox), isTrue);
        final originalAgain = await Hive.openBox<String>(_legacyMemoryBox);
        expect(
          jsonDecode(originalAgain.get(original.id)!)['content'],
          'Last intact legacy copy',
        );
        await originalAgain.close();
        final destinationAgain = await Hive.openBox<String>(
          _memoryBox(local),
          encryptionCipher: HiveAesCipher(key),
        );
        expect(
          destinationAgain.get(original.id),
          destinationValue,
          reason:
              'A verified marker must not authorize either source deletion or an overwrite after partial restore.',
        );
        await destinationAgain.close();
      },
    );
  }
}
