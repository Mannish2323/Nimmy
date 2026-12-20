import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:supabase/supabase.dart' as supabase;

class _AuthenticatedClient extends Fake implements supabase.SupabaseClient {
  _AuthenticatedClient(this.auth);

  @override
  final supabase.GoTrueClient auth;
}

class _FakeSecureStorage extends Fake implements FlutterSecureStorage {
  final Map<String, String> _storage = {};
  final failedWrites = <String>{};
  final failedDeletes = <String>{};
  final deletedKeys = <String>[];
  String? gatedWriteKey;
  Completer<void>? writeEntered;
  Completer<void>? writeGate;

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
    if (key == gatedWriteKey) {
      if (writeEntered?.isCompleted == false) writeEntered!.complete();
      await writeGate?.future;
    }
    if (failedWrites.contains(key)) throw StateError('Fixture storage failure');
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
    deletedKeys.add(key);
    if (failedDeletes.contains(key)) throw StateError('Fixture delete failure');
    _storage.remove(key);
  }
}

class _OwnerSession extends Fake implements supabase.Session {
  _OwnerSession(
    this.user,
    this.accessToken, [
    this.refreshToken = 'owner-refresh-fixture',
  ]);
  @override
  final supabase.User user;
  @override
  final String accessToken;
  @override
  final String? refreshToken;
}

class _OwnerAuthClient extends Fake implements supabase.GoTrueClient {
  _OwnerAuthClient(this.owner)
    : session = _OwnerSession(owner, 'owner-access-fixture');
  final supabase.User owner;
  supabase.Session? session;
  supabase.Session? restoredSession;
  supabase.AuthResponse? signUpResponse;
  Completer<supabase.AuthResponse>? signUpGate;
  String? restoredWith;
  bool rejectRemoteSignOut = false;
  int signOutCalls = 0;
  int unexpectedCalls = 0;
  final events = StreamController<supabase.AuthState>.broadcast(sync: true);
  @override
  supabase.User? get currentUser => session?.user;
  @override
  supabase.Session? get currentSession => session;
  @override
  Stream<supabase.AuthState> get onAuthStateChange => events.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #signUp) {
      final response =
          signUpGate?.future ??
          Future<supabase.AuthResponse>.value(
            signUpResponse ??
                supabase.AuthResponse(session: session, user: owner),
          );
      return response.then((value) {
        session = value.session;
        return value;
      });
    }
    if (invocation.memberName == #setSession) {
      restoredWith = invocation.positionalArguments.single as String;
      session = restoredSession;
      return Future<supabase.AuthResponse>.value(
        supabase.AuthResponse(session: session, user: session?.user),
      );
    }
    if (invocation.memberName == #signInWithPassword) {
      return Future<supabase.AuthResponse>.value(
        supabase.AuthResponse(session: session, user: session?.user),
      );
    }
    if (invocation.memberName == #signOut) {
      signOutCalls++;
      if (rejectRemoteSignOut) {
        return Future<void>.error(StateError('Fixture network failure'));
      }
      session = null;
      events.add(
        const supabase.AuthState(supabase.AuthChangeEvent.signedOut, null),
      );
      return Future<void>.value();
    }
    unexpectedCalls++;
    throw StateError('Unexpected fixture provider operation.');
  }
}

supabase.User _owner(String id) => supabase.User.fromJson({
  'id': id,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': '$id@example.com',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'created_at': '2026-12-10T00:00:00Z',
})!;

AuthService _connected(_OwnerAuthClient provider, _FakeSecureStorage storage) {
  final service = AuthService(
    client: _AuthenticatedClient(provider),
    secureStorage: storage,
  );
  addTearDown(service.dispose);
  return service;
}

Future<void> _flushAuthEvents() => Future<void>.delayed(Duration.zero);

void main() {
  group('AuthService', () {
    late _FakeSecureStorage fakeStorage;
    late AuthService authService;

    setUp(() {
      fakeStorage = _FakeSecureStorage();
      authService = AuthService(client: null, secureStorage: fakeStorage);
      addTearDown(authService.dispose);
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

    test('signup without a session requires confirmation and later explicit sign-in', () async {
      final owner = _owner('confirmation-owner');
      final provider = _OwnerAuthClient(owner)
        ..session = null
        ..signUpResponse = supabase.AuthResponse(user: owner);
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      var ownerCleanupCalls = 0;
      service.bindOwnerTransitionCleanup(
        ownerId: 'local-user',
        cleanup: () async {
          ownerCleanupCalls++;
        },
      );

      final outcome = await service.signUp(
        email: owner.email!,
        password: 'password-fixture',
      );

      expect(outcome, SignUpOutcome.confirmationRequired);
      expect(service.state, isA<AuthUnauthenticated>());
      expect(service.accessToken, isNull);
      expect(fakeStorage._storage, isEmpty);
      expect(ownerCleanupCalls, 0);

      // A provider callback alone must not admit an account. The current app
      // deliberately requires password sign-in after manual email confirmation.
      provider.session = _OwnerSession(owner, 'confirmed-access');
      provider.events.add(
        supabase.AuthState(supabase.AuthChangeEvent.signedIn, provider.session),
      );
      await _flushAuthEvents();
      expect(service.isAuthenticated, isFalse);
      expect(service.accessToken, isNull);

      await service.signIn(email: owner.email!, password: 'password-fixture');
      expect(ownerCleanupCalls, 1);
      expect(service.isAuthenticated, isTrue);
      expect(service.accessToken, 'confirmed-access');
      expect(await fakeStorage.read(key: 'nimmy_auth_restore_state'), 'ready');
    });

    test('signup returns authenticated only after owner cleanup and secure persistence', () async {
      final owner = _owner('signup-owner');
      final session = _OwnerSession(owner, 'signup-access', 'signup-refresh');
      final provider = _OwnerAuthClient(owner)
        ..session = null
        ..signUpResponse = supabase.AuthResponse(session: session, user: owner);
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      final cleanupEntered = Completer<void>();
      final cleanupRelease = Completer<void>();
      service.bindOwnerTransitionCleanup(
        ownerId: 'local-user',
        cleanup: () async {
          cleanupEntered.complete();
          await cleanupRelease.future;
        },
      );

      final signup = service.signUp(
        email: owner.email!,
        password: 'password-fixture',
      );
      await cleanupEntered.future;
      expect(service.state, isA<AuthLoading>());
      expect(service.accessToken, isNull);
      expect(fakeStorage._storage, isEmpty);
      cleanupRelease.complete();

      expect(await signup, SignUpOutcome.authenticated);
      expect(service.isAuthenticated, isTrue);
      expect(service.accessToken, 'signup-access');
      expect(
        await fakeStorage.read(key: 'nimmy_auth_refresh_token'),
        'signup-refresh',
      );
      expect(await fakeStorage.read(key: 'nimmy_auth_restore_state'), 'ready');
    });

    test(
      'signup cannot return authenticated when secure persistence fails',
      () async {
        final owner = _owner('signup-storage-failure');
        final provider = _OwnerAuthClient(owner)
          ..session = null
          ..signUpResponse = supabase.AuthResponse(
            session: _OwnerSession(owner, 'signup-access'),
            user: owner,
          );
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();
        fakeStorage.failedWrites.add('nimmy_auth_refresh_token');

        await expectLater(
          service.signUp(email: owner.email!, password: 'password-fixture'),
          throwsA(isA<StateError>()),
        );

        expect(service.state, isA<AuthUnauthenticated>());
        expect(service.accessToken, isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
        expect(service.isOperationPending, isFalse);
      },
    );

    test(
      'signup without a user is an error, not a confirmation outcome',
      () async {
        final provider = _OwnerAuthClient(_owner('missing-signup-user'))
          ..session = null
          ..signUpResponse = supabase.AuthResponse();
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        await expectLater(
          service.signUp(
            email: 'owner@example.com',
            password: 'password-fixture',
          ),
          throwsA(isA<StateError>()),
        );

        expect(service.state, isA<AuthUnauthenticated>());
        expect(fakeStorage._storage, isEmpty);
        expect(service.isOperationPending, isFalse);
      },
    );

    test(
      'a signup response arriving after sign-out cannot admit the owner',
      () async {
        final owner = _owner('late-signup-owner');
        final provider = _OwnerAuthClient(owner)
          ..session = null
          ..signUpGate = Completer<supabase.AuthResponse>();
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        final signup = service.signUp(
          email: owner.email!,
          password: 'password-fixture',
        );
        expect(service.state, isA<AuthLoading>());
        await service.signOut();
        final rejected = expectLater(signup, throwsA(isA<StateError>()));
        provider.signUpGate!.complete(
          supabase.AuthResponse(
            session: _OwnerSession(owner, 'late-access'),
            user: owner,
          ),
        );
        await rejected;

        expect(service.state, isA<AuthUnauthenticated>());
        expect(service.accessToken, isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_token'), isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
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
      addTearDown(provider.events.close);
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
      final provider = _OwnerAuthClient(_owner('authenticated-owner-fixture'));
      addTearDown(provider.events.close);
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

    test(
      'restoration persists the returned rotated refresh credential',
      () async {
        final owner = _owner('restored-owner');
        final provider = _OwnerAuthClient(owner)
          ..session = null
          ..restoredSession = _OwnerSession(owner, 'new-access', 'new-refresh');
        addTearDown(provider.events.close);
        await fakeStorage.write(
          key: 'nimmy_auth_refresh_token',
          value: 'old-refresh',
        );
        final service = _connected(provider, fakeStorage);

        await service.initialize();

        expect(provider.restoredWith, 'old-refresh');
        expect(service.isAuthenticated, isTrue);
        expect(await fakeStorage.read(key: 'nimmy_auth_token'), 'new-access');
        expect(
          await fakeStorage.read(key: 'nimmy_auth_refresh_token'),
          'new-refresh',
        );
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'ready',
        );
      },
    );

    test(
      'same-owner provider refresh persists both rotated credentials',
      () async {
        final owner = _owner('refresh-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        provider.session = _OwnerSession(
          owner,
          'rotated-access',
          'rotated-refresh',
        );
        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.tokenRefreshed,
            provider.session,
          ),
        );
        await _flushAuthEvents();

        expect(service.isAuthenticated, isTrue);
        expect(service.accessToken, 'rotated-access');
        expect(
          await fakeStorage.read(key: 'nimmy_auth_refresh_token'),
          'rotated-refresh',
        );
      },
    );

    test(
      'a delayed refresh cannot persist credentials after sign-out',
      () async {
        final owner = _owner('racing-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();
        fakeStorage
          ..gatedWriteKey = 'nimmy_auth_refresh_token'
          ..writeEntered = Completer<void>()
          ..writeGate = Completer<void>();
        provider.session = _OwnerSession(owner, 'late-access', 'late-refresh');
        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.tokenRefreshed,
            provider.session,
          ),
        );
        await fakeStorage.writeEntered!.future;

        final signOut = service.signOut();
        expect(service.isAuthenticated, isFalse);
        expect(service.accessToken, isNull);
        fakeStorage.writeGate!.complete();
        await signOut;

        expect(await fakeStorage.read(key: 'nimmy_auth_token'), isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
        expect(service.sessionWarning, isNull);
      },
    );

    test(
      'provider sign-out closes the owner boundary and blocks restoration',
      () async {
        final provider = _OwnerAuthClient(_owner('expired-owner'));
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        provider.session = null;
        provider.events.add(
          const supabase.AuthState(supabase.AuthChangeEvent.signedOut, null),
        );
        expect(service.isAuthenticated, isFalse);
        expect(service.accessToken, isNull);
        await _flushAuthEvents();

        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
      },
    );

    test(
      'other-owner and late signed-out session events cannot restore access',
      () async {
        final owner = _owner('current-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        provider.session = _OwnerSession(
          _owner('different-owner'),
          'other-access',
          'other-refresh',
        );
        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.tokenRefreshed,
            provider.session,
          ),
        );
        await _flushAuthEvents();
        expect(service.currentUser.id, owner.id);
        expect(service.accessToken, isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_refresh_token'),
          'owner-refresh-fixture',
        );

        await service.signOut();
        provider.session = _OwnerSession(
          owner,
          'stale-access',
          'stale-refresh',
        );
        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.signedIn,
            provider.session,
          ),
        );
        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.tokenRefreshed,
            provider.session,
          ),
        );
        await _flushAuthEvents();
        expect(service.isAuthenticated, isFalse);
        expect(service.accessToken, isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
      },
    );

    test('failed session persistence cannot report successful sign-in or restore a partial write', () async {
      final provider = _OwnerAuthClient(_owner('write-failure-owner'));
      addTearDown(provider.events.close);
      fakeStorage.failedWrites.add('nimmy_auth_refresh_token');
      final service = _connected(provider, fakeStorage);

      await expectLater(
        service.signIn(
          email: 'fixture@example.com',
          password: 'fixture-password',
        ),
        throwsA(isA<StateError>()),
      );

      expect(service.isAuthenticated, isFalse);
      expect(service.accessToken, isNull);
      expect(
        await fakeStorage.read(key: 'nimmy_auth_restore_state'),
        'blocked',
      );
      fakeStorage.failedWrites.clear();
      final restarted = _connected(provider, fakeStorage);
      await restarted.initialize();
      expect(restarted.isAuthenticated, isFalse);
      expect(restarted.accessToken, isNull);
      expect(provider.restoredWith, isNull);
    });

    test('sign-out attempts both deletes and marker blocks leftover SDK credentials', () async {
      final provider = _OwnerAuthClient(_owner('delete-failure-owner'))
        ..rejectRemoteSignOut = true;
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      fakeStorage.failedDeletes.add('nimmy_auth_token');

      await expectLater(service.signOut(), throwsA(isA<StateError>()));

      expect(service.isAuthenticated, isFalse);
      expect(service.accessToken, isNull);
      expect(
        fakeStorage.deletedKeys,
        containsAll(['nimmy_auth_token', 'nimmy_auth_refresh_token']),
      );
      expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
      expect(
        await fakeStorage.read(key: 'nimmy_auth_restore_state'),
        'blocked',
      );
      expect(service.sessionWarning, contains('could not be fully cleared'));
      final restarted = _connected(provider, fakeStorage);
      await restarted.initialize();
      expect(restarted.isAuthenticated, isFalse);
      expect(restarted.accessToken, isNull);
    });

    test('failure to write the logout marker is surfaced even when deletes succeed', () async {
      final provider = _OwnerAuthClient(_owner('marker-failure-owner'));
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      fakeStorage.failedWrites.add('nimmy_auth_restore_state');

      await expectLater(service.signOut(), throwsA(isA<StateError>()));

      expect(service.isAuthenticated, isFalse);
      expect(await fakeStorage.read(key: 'nimmy_auth_token'), isNull);
      expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
      expect(service.sessionWarning, contains('could not be fully cleared'));
      expect(service.isOperationPending, isFalse);
    });

    test(
      'refresh storage failure closes access and clears restorable credentials',
      () async {
        final owner = _owner('refresh-storage-failure-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();
        fakeStorage.failedWrites.add('nimmy_auth_refresh_token');
        provider.session = _OwnerSession(owner, 'new-access', 'new-refresh');

        provider.events.add(
          supabase.AuthState(
            supabase.AuthChangeEvent.tokenRefreshed,
            provider.session,
          ),
        );
        await _flushAuthEvents();

        expect(service.isAuthenticated, isFalse);
        expect(service.accessToken, isNull);
        expect(service.sessionWarning, contains('could not be saved securely'));
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
      },
    );

    test(
      'remote logout failure still durably closes access on this device',
      () async {
        final provider = _OwnerAuthClient(_owner('offline-owner'))
          ..rejectRemoteSignOut = true;
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();

        await service.signOut();

        expect(service.isAuthenticated, isFalse);
        expect(service.accessToken, isNull);
        expect(service.sessionWarning, isNull);
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
      },
    );
    test('logout waits for native owner revocation before clearing credentials or returning', () async {
      final owner = _owner('guarded-owner');
      final provider = _OwnerAuthClient(owner);
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      final entered = Completer<void>();
      final release = Completer<void>();
      service.bindOwnerTransitionCleanup(
        ownerId: owner.id,
        cleanup: () {
          entered.complete();
          return release.future;
        },
      );
      var completed = false;
      final logout = service.signOut().then((_) => completed = true);
      await entered.future;

      expect(service.isAuthenticated, isFalse);
      expect(service.accessToken, isNull);
      expect(completed, isFalse);
      expect(fakeStorage.deletedKeys, isEmpty);
      expect(await fakeStorage.read(key: 'nimmy_auth_restore_state'), 'ready');
      expect(provider.signOutCalls, 0);

      release.complete();
      await logout;
      expect(completed, isTrue);
      expect(provider.signOutCalls, 1);
      expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
      expect(
        await fakeStorage.read(key: 'nimmy_auth_restore_state'),
        'blocked',
      );
    });

    test('failed native cleanup blocks durable logout and retry keeps the new local lease', () async {
      final owner = _owner('cleanup-failure-owner');
      final provider = _OwnerAuthClient(owner);
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      var reject = true;
      var previousCleanupCalls = 0;
      service.bindOwnerTransitionCleanup(
        ownerId: owner.id,
        cleanup: () async {
          previousCleanupCalls++;
          if (reject) throw StateError('Fixture native persistence failure');
        },
      );

      await expectLater(service.signOut(), throwsA(isA<StateError>()));

      expect(provider.signOutCalls, 0);
      expect(fakeStorage.deletedKeys, isEmpty);
      expect(await fakeStorage.read(key: 'nimmy_auth_restore_state'), 'ready');
      expect(
        service.sessionWarning,
        contains('reminder cleanup was not confirmed'),
      );
      var localCleanupCalls = 0;
      service.bindOwnerTransitionCleanup(
        ownerId: 'local-user',
        cleanup: () async {
          localCleanupCalls++;
        },
      );
      reject = false;
      await service.signOut();

      expect(previousCleanupCalls, 2);
      expect(localCleanupCalls, 0);
      expect(provider.signOutCalls, 1);
      expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
    });

    test('credential-cleanup retry cannot revoke a newly bound local reminder lease', () async {
      final owner = _owner('credential-retry-owner');
      final provider = _OwnerAuthClient(owner);
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      await service.initialize();
      var accountCleanupCalls = 0;
      service.bindOwnerTransitionCleanup(
        ownerId: owner.id,
        cleanup: () async {
          accountCleanupCalls++;
        },
      );
      fakeStorage.failedDeletes.add('nimmy_auth_refresh_token');
      await expectLater(service.signOut(), throwsA(isA<StateError>()));
      expect(accountCleanupCalls, 1);

      var localCleanupCalls = 0;
      service.bindOwnerTransitionCleanup(
        ownerId: 'local-user',
        cleanup: () async {
          localCleanupCalls++;
        },
      );
      fakeStorage.failedDeletes.clear();
      await service.signOut();

      expect(localCleanupCalls, 0);
      expect(accountCleanupCalls, 1);
      expect(service.sessionWarning, isNull);
    });

    test('new sign-in cannot persist or admit its owner before old reminder cleanup', () async {
      final provider = _OwnerAuthClient(_owner('new-owner'));
      addTearDown(provider.events.close);
      final service = _connected(provider, fakeStorage);
      final entered = Completer<void>();
      final release = Completer<void>();
      service.bindOwnerTransitionCleanup(
        ownerId: 'local-user',
        cleanup: () {
          entered.complete();
          return release.future;
        },
      );
      final signIn = service.signIn(
        email: 'fixture@example.com',
        password: 'fixture-password',
      );
      await entered.future;

      expect(service.state, isA<AuthLoading>());
      expect(service.accessToken, isNull);
      expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);

      release.complete();
      await signIn;
      expect(service.currentUser.id, 'new-owner');
      expect(service.accessToken, 'owner-access-fixture');
      expect(await fakeStorage.read(key: 'nimmy_auth_restore_state'), 'ready');
    });

    test(
      'rejected sign-in does not revoke the current local reminder lease',
      () async {
        final provider = _OwnerAuthClient(_owner('rejected-owner'))
          ..session = null;
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        var cleanupCalls = 0;
        service.bindOwnerTransitionCleanup(
          ownerId: 'local-user',
          cleanup: () async {
            cleanupCalls++;
          },
        );

        await expectLater(
          service.signIn(
            email: 'fixture@example.com',
            password: 'fixture-password',
          ),
          throwsA(isA<StateError>()),
        );

        expect(cleanupCalls, 0);
        expect(service.currentUser.id, 'local-user');
      },
    );

    test(
      'provider sign-out awaits native revocation before stored cleanup',
      () async {
        final owner = _owner('revoked-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();
        final entered = Completer<void>();
        final release = Completer<void>();
        service.bindOwnerTransitionCleanup(
          ownerId: owner.id,
          cleanup: () {
            entered.complete();
            return release.future;
          },
        );
        provider.session = null;
        provider.events.add(
          const supabase.AuthState(supabase.AuthChangeEvent.signedOut, null),
        );
        await entered.future;
        expect(service.isAuthenticated, isFalse);
        expect(fakeStorage.deletedKeys, isEmpty);

        release.complete();
        await _flushAuthEvents();
        expect(await fakeStorage.read(key: 'nimmy_auth_refresh_token'), isNull);
        expect(
          await fakeStorage.read(key: 'nimmy_auth_restore_state'),
          'blocked',
        );
      },
    );

    test('cleanup registration rejects a different owner', () async {
      expect(
        () => authService.bindOwnerTransitionCleanup(
          ownerId: 'another-owner',
          cleanup: () async {},
        ),
        throwsA(isA<StateError>()),
      );
    });

    test(
      'overlapping logout requests share one native and remote cleanup',
      () async {
        final owner = _owner('shared-logout-owner');
        final provider = _OwnerAuthClient(owner);
        addTearDown(provider.events.close);
        final service = _connected(provider, fakeStorage);
        await service.initialize();
        final entered = Completer<void>();
        final release = Completer<void>();
        var cleanupCalls = 0;
        service.bindOwnerTransitionCleanup(
          ownerId: owner.id,
          cleanup: () {
            cleanupCalls++;
            entered.complete();
            return release.future;
          },
        );

        final first = service.signOut();
        final second = service.signOut();
        expect(identical(first, second), isTrue);
        await entered.future;
        expect(cleanupCalls, 1);
        release.complete();
        await Future.wait([first, second]);
        expect(provider.signOutCalls, 1);
        expect(service.isOperationPending, isFalse);
      },
    );
  });
}
