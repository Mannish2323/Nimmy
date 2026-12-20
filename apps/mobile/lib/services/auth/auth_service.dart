import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase/supabase.dart' as supabase;

import '../../core/logging/nimmy_logger.dart';

class NimmyAuthUser {
  const NimmyAuthUser({
    required this.id,
    required this.email,
    this.displayName,
    this.isCloudAuthenticated = true,
  });

  final String id;
  final String email;
  final String? displayName;
  final bool isCloudAuthenticated;

  static const local = NimmyAuthUser(
    id: 'local-user',
    email: 'local@device.nimmy',
    displayName: 'Local User',
    isCloudAuthenticated: false,
  );
}

sealed class AuthState {
  const AuthState();
}

class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated();
}

class AuthAuthenticated extends AuthState {
  const AuthAuthenticated(this.user);
  final NimmyAuthUser user;
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

enum SignUpOutcome { authenticated, confirmationRequired }

class AuthService extends ChangeNotifier {
  AuthService({
    supabase.SupabaseClient? client,
    FlutterSecureStorage? secureStorage,
  }) : _client = client,
       _secureStorage =
           secureStorage ??
           const FlutterSecureStorage(
             aOptions: AndroidOptions(encryptedSharedPreferences: true),
           );

  final supabase.SupabaseClient? _client;
  final FlutterSecureStorage _secureStorage;
  StreamSubscription<supabase.AuthState>? _authSubscription;
  Future<void> _storageQueue = Future<void>.value();
  int _authGeneration = 0;
  bool _disposed = false;
  bool _explicitOperation = false;
  bool _sessionEventsEnabled = false;
  String? _sessionWarning;
  Future<void> Function()? _ownerTransitionCleanup;
  Future<void> Function()? _pendingOwnerCleanup;
  Future<void>? _signOutOperation;

  AuthState _state = const AuthUnauthenticated();
  AuthState get state => _state;
  String? get sessionWarning => _sessionWarning;
  bool get isOperationPending => _explicitOperation;

  NimmyAuthUser get currentUser => switch (_state) {
    AuthAuthenticated(:final user) => user,
    _ => NimmyAuthUser.local,
  };

  bool get isAuthenticated => switch (_state) {
    AuthAuthenticated(:final user) => user.isCloudAuthenticated,
    _ => false,
  };

  bool get isCloudAvailable => _client != null;

  /// Bootstrap binds the active owner's native reminder lease. Authentication
  /// must await its revocation before reporting logout or admitting a new owner.
  void bindOwnerTransitionCleanup({
    required String ownerId,
    required Future<void> Function() cleanup,
  }) {
    if (_disposed || _state is AuthLoading || currentUser.id != ownerId) {
      throw StateError(
        'The owner changed before its cleanup boundary was bound.',
      );
    }
    _ownerTransitionCleanup = cleanup;
  }

  /// Current owner-bound token for authenticated server requests. A provider
  /// session left over during a local/profile transition is not authorization.
  String? get accessToken {
    try {
      if (!isAuthenticated) return null;
      final session = _client?.auth.currentSession;
      if (session == null || session.user.id != currentUser.id) return null;
      return session.accessToken;
    } catch (_) {
      return null;
    }
  }

  static const _tokenKey = 'nimmy_auth_token';
  static const _refreshTokenKey = 'nimmy_auth_refresh_token';
  static const _restoreStateKey = 'nimmy_auth_restore_state';

  Future<void> initialize() async {
    if (_disposed || _explicitOperation) return;
    NimmyLogger.info(
      'Initializing AuthService...',
      category: LogCategory.security,
    );
    if (_client == null) {
      NimmyLogger.info(
        'Supabase not configured; running in local auth mode.',
        category: LogCategory.security,
      );
      _state = const AuthUnauthenticated();
      notifyListeners();
      return;
    }

    final generation = ++_authGeneration;
    _sessionEventsEnabled = false;
    _sessionWarning = null;
    try {
      // A durable logout marker takes precedence over leftover SDK/storage
      // credentials if cleanup was interrupted or the device rejected a delete.
      final restoreState = await _secureStorage.read(key: _restoreStateKey);
      if (!_isCurrent(generation)) return;
      if (restoreState != null && restoreState != 'ready') return;

      final currentSession = _client.auth.currentSession;
      if (currentSession != null) {
        await _persistSession(currentSession, generation);
        if (!_isCurrent(generation)) return;
        _sessionEventsEnabled = true;
        _setAuthenticatedUser(currentSession.user);
        return;
      }

      final savedRefreshToken = await _secureStorage.read(
        key: _refreshTokenKey,
      );
      if (!_isCurrent(generation)) return;
      if (savedRefreshToken != null && savedRefreshToken.isNotEmpty) {
        NimmyLogger.info(
          'Restoring session from secure storage...',
          category: LogCategory.security,
        );
        final response = await _client.auth.setSession(savedRefreshToken);
        if (!_isCurrent(generation)) return;
        final session = response.session;
        if (session != null) {
          // setSession refreshes/rotates the token. Persist that returned token,
          // otherwise the next process restart reuses an obsolete credential.
          await _persistSession(session, generation);
          if (!_isCurrent(generation)) return;
          _sessionEventsEnabled = true;
          _setAuthenticatedUser(session.user);
          return;
        }
      }
    } catch (_) {
      if (_isCurrent(generation)) {
        _sessionWarning =
            'Your cloud session could not be restored securely. Sign in again.';
      }
      NimmyLogger.warn(
        'Session restoration failed; keeping unauthenticated.',
        category: LogCategory.security,
      );
    } finally {
      if (_isCurrent(generation)) {
        _listenForSessionChanges();
        if (!_sessionEventsEnabled) {
          _state = const AuthUnauthenticated();
          notifyListeners();
        }
      }
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    if (_client == null) {
      throw StateError('Cloud authentication is not configured in this build.');
    }

    final ownerCleanup = _captureOwnerCleanup();
    final generation = _beginExplicitOperation();

    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = response.user;
      final session = response.session;
      if (user == null || session == null) {
        throw StateError(
          'Sign in succeeded but no valid user session was returned.',
        );
      }

      _requireCurrent(generation);
      await _runOwnerCleanup(ownerCleanup);
      _requireCurrent(generation);
      await _persistSession(session, generation);
      _requireCurrent(generation);
      _sessionEventsEnabled = true;
      _setAuthenticatedUser(user);
      NimmyLogger.info(
        'User successfully authenticated',
        category: LogCategory.security,
      );
    } catch (e) {
      if (_isCurrent(generation)) {
        _state = const AuthUnauthenticated();
        notifyListeners();
      }
      NimmyLogger.warn(
        'Authentication failed',
        category: LogCategory.security,
        error: e,
      );
      rethrow;
    } finally {
      if (_isCurrent(generation)) {
        _explicitOperation = false;
        _listenForSessionChanges();
      }
    }
  }

  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (_client == null) {
      throw StateError('Cloud authentication is not configured in this build.');
    }

    final ownerCleanup = _captureOwnerCleanup();
    final generation = _beginExplicitOperation();

    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: displayName != null ? {'display_name': displayName.trim()} : null,
      );

      final user = response.user;
      final session = response.session;
      _requireCurrent(generation);
      if (user == null) {
        throw StateError('Sign up succeeded but no user was returned.');
      }

      if (session != null) {
        await _runOwnerCleanup(ownerCleanup);
        _requireCurrent(generation);
        await _persistSession(session, generation);
        _requireCurrent(generation);
        _sessionEventsEnabled = true;
        _setAuthenticatedUser(user);
      } else {
        // Confirmation email required
        _state = const AuthUnauthenticated();
        notifyListeners();
      }
      NimmyLogger.info(
        session == null
            ? 'Sign-up request completed without an authenticated session.'
            : 'User registered with a securely saved session.',
        category: LogCategory.security,
      );
      return session == null
          ? SignUpOutcome.confirmationRequired
          : SignUpOutcome.authenticated;
    } catch (e) {
      if (_isCurrent(generation)) {
        _state = const AuthUnauthenticated();
        notifyListeners();
      }
      NimmyLogger.warn(
        'Registration failed',
        category: LogCategory.security,
        error: e,
      );
      rethrow;
    } finally {
      if (_isCurrent(generation)) {
        _explicitOperation = false;
        _listenForSessionChanges();
      }
    }
  }

  Future<void> signOut() => _signOutOperation ??= _signOut().whenComplete(() {
    _signOutOperation = null;
  });

  Future<void> _signOut() async {
    NimmyLogger.info('Signing out user...', category: LogCategory.security);
    if (_disposed) return;
    // A retry from the local profile cleans the captured old owner only. It
    // must not disable the separate local profile's newly restored reminders.
    final ownerCleanup = _captureOwnerCleanup(
      includeCurrent: isAuthenticated || _state is AuthLoading,
    );
    final generation = ++_authGeneration;
    _explicitOperation = true;
    _sessionEventsEnabled = false;
    _sessionWarning = null;
    // Close the owner boundary immediately, before either network or storage.
    _state = const AuthUnauthenticated();
    notifyListeners();
    try {
      await _runOwnerCleanup(ownerCleanup);
    } catch (_) {
      if (_isCurrent(generation)) {
        _sessionWarning = 'This session is closed, but Android reminder cleanup was not confirmed. Keep Nimmy open and retry sign out.';
        _explicitOperation = false;
        notifyListeners();
      }
      // Do not persist a successful logout or revoke the remote session while
      // the previous owner's native notification lease may still be durable.
      throw StateError('Android reminder owner cleanup was not confirmed.');
    }
    Object? cleanupError;
    try {
      await _clearStoredSession();
    } catch (error) {
      cleanupError = error;
      if (_isCurrent(generation)) {
        _sessionWarning = 'This session is closed, but stored sign-in data could not be fully cleared. Retry sign out before leaving this device.';
        notifyListeners();
      }
    }
    try {
      if (_client != null) {
        await _client.auth.signOut();
      }
    } catch (_) {
      NimmyLogger.warn(
        'Remote sign out could not be confirmed; local session is closed.',
        category: LogCategory.security,
      );
    } finally {
      if (_isCurrent(generation)) {
        _explicitOperation = false;
        notifyListeners();
      }
    }
    if (cleanupError != null) {
      throw StateError(
        'The session is closed, but stored sign-in data could not be fully cleared.',
      );
    }
  }

  Future<void> resetPassword({required String email}) async {
    if (_client == null) {
      throw StateError('Cloud authentication is not configured in this build.');
    }

    NimmyLogger.info(
      'Requesting password reset...',
      category: LogCategory.security,
    );
    await _client.auth.resetPasswordForEmail(email.trim());
  }

  Future<void> deleteAccount() async {
    if (_client == null || !isAuthenticated) {
      throw StateError('Must be authenticated to delete an account.');
    }

    // Signing out does not delete an account or its cloud data. Keep this
    // boundary explicit until a verified server-side deletion flow exists.
    throw UnsupportedError(
      'Account deletion is not available in this version.',
    );
  }

  void _setAuthenticatedUser(supabase.User user) {
    if (_disposed) return;
    _state = AuthAuthenticated(
      NimmyAuthUser(
        id: user.id,
        email: user.email ?? 'unknown@nimmy.ai',
        displayName: user.userMetadata?['display_name'] as String?,
        isCloudAuthenticated: true,
      ),
    );
    notifyListeners();
  }

  bool _isCurrent(int generation) =>
      !_disposed && generation == _authGeneration;

  void _requireCurrent(int generation) {
    if (!_isCurrent(generation)) {
      throw StateError('This authentication request is no longer active.');
    }
  }

  Future<void> Function()? _captureOwnerCleanup({bool includeCurrent = true}) {
    final pending = _pendingOwnerCleanup;
    final current = includeCurrent ? _ownerTransitionCleanup : null;
    if (pending == null && current == null) return null;
    return () async {
      await pending?.call();
      if (current != null && !identical(current, pending)) await current();
    };
  }

  Future<void> _runOwnerCleanup(Future<void> Function()? cleanup) async {
    if (cleanup == null) return;
    _pendingOwnerCleanup = cleanup;
    await cleanup();
    if (identical(_pendingOwnerCleanup, cleanup)) _pendingOwnerCleanup = null;
  }

  int _beginExplicitOperation() {
    if (_disposed || _explicitOperation) {
      throw StateError('Another authentication operation is still finishing.');
    }
    _explicitOperation = true;
    _sessionEventsEnabled = false;
    _sessionWarning = null;
    final generation = ++_authGeneration;
    _state = const AuthLoading();
    notifyListeners();
    return generation;
  }

  void _listenForSessionChanges() {
    if (_disposed || _client == null || _authSubscription != null) return;
    _authSubscription = _client.auth.onAuthStateChange.listen(
      (change) {
        if (_disposed || _explicitOperation || !_sessionEventsEnabled) return;
        if (change.event == supabase.AuthChangeEvent.signedOut) {
          // Expiration or provider revocation must close the owner vault too.
          final generation = ++_authGeneration;
          final ownerCleanup = _captureOwnerCleanup();
          _sessionEventsEnabled = false;
          _state = const AuthUnauthenticated();
          notifyListeners();
          unawaited(_clearAfterProviderSignOut(generation, ownerCleanup));
          return;
        }
        final session = change.session;
        if (change.event != supabase.AuthChangeEvent.tokenRefreshed ||
            session == null ||
            !isAuthenticated ||
            session.user.id != currentUser.id) {
          return;
        }
        unawaited(_persistRefreshedSession(session, _authGeneration));
      },
      onError: (Object _, StackTrace __) {
        // A transport error alone is not proof of sign-out. Request authorization
        // still checks the current owner-bound SDK session on every request.
        NimmyLogger.warn(
          'An authentication event could not be received.',
          category: LogCategory.security,
        );
      },
    );
  }

  Future<void> _persistRefreshedSession(
    supabase.Session session,
    int generation,
  ) async {
    try {
      await _persistSession(session, generation);
    } catch (_) {
      if (!_isCurrent(generation)) return;
      final closedGeneration = ++_authGeneration;
      final ownerCleanup = _captureOwnerCleanup();
      _sessionEventsEnabled = false;
      _sessionWarning =
          'Your refreshed session could not be saved securely. Sign in again.';
      _state = const AuthUnauthenticated();
      notifyListeners();
      unawaited(_clearAfterProviderSignOut(closedGeneration, ownerCleanup));
    }
  }

  Future<void> _clearAfterProviderSignOut(
    int generation,
    Future<void> Function()? ownerCleanup,
  ) async {
    try {
      await _runOwnerCleanup(ownerCleanup);
      if (!_isCurrent(generation)) return;
      await _clearStoredSession();
    } catch (_) {
      if (!_isCurrent(generation)) return;
      _sessionWarning = 'The cloud session ended, but owner reminders or stored sign-in data could not be fully cleared. Retry sign out.';
      notifyListeners();
    }
  }

  Future<void> _queueStorage(Future<void> Function() work) {
    final result = _storageQueue.then((_) => work());
    _storageQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _persistSession(
    supabase.Session session,
    int generation,
  ) => _queueStorage(() async {
    _requireCurrent(generation);
    try {
      // Interrupted/partial persistence cannot revive the previous credentials.
      await _secureStorage.write(key: _restoreStateKey, value: 'blocked');
      _requireCurrent(generation);
      final refreshToken = session.refreshToken;
      if (refreshToken == null || refreshToken.isEmpty) {
        throw StateError(
          'A restorable authentication session was not returned.',
        );
      }
      await _secureStorage.write(key: _tokenKey, value: session.accessToken);
      _requireCurrent(generation);
      await _secureStorage.write(key: _refreshTokenKey, value: refreshToken);
      _requireCurrent(generation);
      await _secureStorage.write(key: _restoreStateKey, value: 'ready');
    } catch (_) {
      NimmyLogger.warn(
        'Failed to securely store the authentication session.',
        category: LogCategory.security,
      );
      throw StateError(
        'The authentication session could not be saved securely.',
      );
    }
  });

  Future<void> _clearStoredSession() => _queueStorage(() async {
    // A cleanup already queued before a new sign-in must finish first even if
    // its old owner generation has ended. All session writes use this queue.
    var failed = false;
    try {
      await _secureStorage.write(key: _restoreStateKey, value: 'blocked');
    } catch (_) {
      failed = true;
    }
    // Attempt both deletes independently. A failure on the access token must
    // never skip removal of the refresh credential used on the next launch.
    for (final key in [_tokenKey, _refreshTokenKey]) {
      try {
        await _secureStorage.delete(key: key);
      } catch (_) {
        failed = true;
      }
    }
    if (failed) {
      throw StateError(
        'Stored authentication data could not be fully cleared.',
      );
    }
  });

  @override
  void dispose() {
    _disposed = true;
    ++_authGeneration;
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }
}
