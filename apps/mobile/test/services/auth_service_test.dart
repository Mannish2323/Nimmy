import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:supabase/supabase.dart';

class _AuthenticatedClient extends Fake implements SupabaseClient {
  _AuthenticatedClient(this.auth);

  @override
  final GoTrueClient auth;
}

class _AuthenticatedAuthClient extends Fake implements GoTrueClient {
  int unexpectedCalls = 0;

  @override
  User? get currentUser => User.fromJson({
    'id': 'authenticated-owner-fixture',
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': 'owner@example.com',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-12-10T00:00:00Z',
  });

  @override
  dynamic noSuchMethod(Invocation invocation) {
    unexpectedCalls++;
    throw StateError('Unsupported deletion must not call the auth provider.');
  }
}

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _storage = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value != null) {
      _storage[key] = value;
    } else {
      _storage.remove(key);
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _storage[key];
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _storage.remove(key);
  }
}

class _OwnerSession extends Fake implements Session {
  _OwnerSession(this.user, this.accessToken);
  @override
  final User user;
  @override
  final String accessToken;
}

class _OwnerAuthClient extends Fake implements GoTrueClient {
  _OwnerAuthClient(this.owner);
  final User owner;
  Session? session;
  @override
  User? get currentUser => owner;
  @override
  Session? get currentSession => session;
}

User _owner(String id) => User.fromJson({
  'id': id,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': '$id@example.com',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'created_at': '2026-12-10T00:00:00Z',
})!;

void main() {
  group('AuthService', () {
    late _FakeSecureStorage fakeStorage;
    late AuthService authService;

    setUp(() {
      fakeStorage = _FakeSecureStorage();
      authService = AuthService(client: null, secureStorage: fakeStorage);
    });

    test(
      'initializes with unauthenticated local profile when client is null',
      () async {
        await authService.initialize();

        expect(authService.state, isA<AuthUnauthenticated>());
        expect(authService.isAuthenticated, isFalse);
        expect(authService.isCloudAvailable, isFalse);
        expect(authService.currentUser.id, 'local-user');
        expect(authService.currentUser.isCloudAuthenticated, isFalse);
      },
    );

    test(
      'refuses sign-in with explicit error when cloud is unconfigured',
      () async {
        await authService.initialize();

        expect(
          () => authService.signIn(
            email: 'user@example.com',
            password: 'password123',
          ),
          throwsA(isA<StateError>()),
        );
        expect(authService.state, isA<AuthUnauthenticated>());
      },
    );

    test(
      'refuses sign-up with explicit error when cloud is unconfigured',
      () async {
        await authService.initialize();

        expect(
          () => authService.signUp(
            email: 'new@example.com',
            password: 'password123',
          ),
          throwsA(isA<StateError>()),
        );
        expect(authService.state, isA<AuthUnauthenticated>());
      },
    );

    test(
      'refuses password reset with explicit error when cloud is unconfigured',
      () async {
        await authService.initialize();

        expect(
          () => authService.resetPassword(email: 'user@example.com'),
          throwsA(isA<StateError>()),
        );
      },
    );

    test(
      'signs out cleanly, clears tokens, and reverts to local state',
      () async {
        await fakeStorage.write(
          key: 'nimmy_auth_token',
          value: 'secret-token-123',
        );
        await fakeStorage.write(
          key: 'nimmy_auth_refresh_token',
          value: 'refresh-token-456',
        );

        await authService.signOut();

        expect(authService.state, isA<AuthUnauthenticated>());
        expect(authService.isAuthenticated, isFalse);
        expect(await fakeStorage.read(key: 'nimmy_auth_token'), isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
      },
    );

    test('refuses account deletion when not authenticated', () async {
      await authService.initialize();

      expect(() => authService.deleteAccount(), throwsA(isA<StateError>()));
    });

    test('access token requires active authentication and matching session owner', () async {
      final first = _owner('first-owner');
      final second = _owner('second-owner');
      final provider = _OwnerAuthClient(first)
        ..session = _OwnerSession(first, 'first-token-fixture');
      final service = AuthService(
        client: _AuthenticatedClient(provider),
        secureStorage: fakeStorage,
      );
      addTearDown(service.dispose);
      expect(
        service.accessToken,
        isNull,
        reason:
            'An SDK session alone must not authorize an unauthenticated UI.',
      );
      await service.initialize();
      expect(service.accessToken, 'first-token-fixture');
      provider.session = _OwnerSession(second, 'second-token-fixture');
      expect(
        service.accessToken,
        isNull,
        reason:
            'A changed SDK owner must not be used by the old owner workspace.',
      );
      provider.session = null;
      expect(service.accessToken, isNull);
    });

    test('authenticated deletion is unsupported without signing out or clearing tokens', () async {
      final provider = _AuthenticatedAuthClient();
      final service = AuthService(
        client: _AuthenticatedClient(provider),
        secureStorage: fakeStorage,
      );
      await fakeStorage.write(
        key: 'nimmy_auth_token',
        value: 'owner-access-fixture',
      );
      await fakeStorage.write(
        key: 'nimmy_auth_refresh_token',
        value: 'owner-refresh-fixture',
      );
      await service.initialize();
      expect(service.isAuthenticated, isTrue);
      expect(service.currentUser.id, 'authenticated-owner-fixture');

      await expectLater(
        service.deleteAccount(),
        throwsA(
          isA<UnsupportedError>().having(
            (error) => error.message,
            'message',
            contains('not available'),
          ),
        ),
      );

      expect(service.isAuthenticated, isTrue);
      expect(service.currentUser.id, 'authenticated-owner-fixture');
      expect(
        await fakeStorage.read(key: 'nimmy_auth_token'),
        'owner-access-fixture',
      );
      expect(
        await fakeStorage.read(key: 'nimmy_auth_refresh_token'),
        'owner-refresh-fixture',
      );
      expect(provider.unexpectedCalls, 0);
      service.dispose();
    });
  });
}
