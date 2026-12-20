import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nimmy/features/auth/auth_screen.dart';
import 'package:nimmy/services/auth/auth_service.dart';
import 'package:provider/provider.dart';
import 'package:supabase/supabase.dart' as supabase;

class _MemoryStorage extends Fake implements FlutterSecureStorage {
  final values = <String, String>{};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final key = invocation.namedArguments[#key] as String;
    if (invocation.memberName == #read) {
      return Future<String?>.value(values[key]);
    }
    if (invocation.memberName == #write) {
      final value = invocation.namedArguments[#value] as String?;
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
      return Future<void>.value();
    }
    if (invocation.memberName == #delete) {
      values.remove(key);
      return Future<void>.value();
    }
    throw StateError('Unexpected fixture storage operation.');
  }
}

class _FixtureSession extends Fake implements supabase.Session {
  _FixtureSession(this.user);
  @override
  final supabase.User user;
  @override
  String get accessToken => 'owner-access-fixture';
  @override
  String get refreshToken => 'owner-refresh-fixture';
}

class _AuthProvider extends Fake implements supabase.GoTrueClient {
  final owner = supabase.User.fromJson({
    'id': 'owner-fixture',
    'aud': 'authenticated',
    'role': 'authenticated',
    'email': 'owner@example.com',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'created_at': '2026-12-10T00:00:00Z',
  })!;
  final events = StreamController<supabase.AuthState>.broadcast(sync: true);
  bool signupHasSession = false;
  Object? signupError;
  int signupCalls = 0;
  int signinCalls = 0;
  String? signinEmail;
  supabase.Session? session;

  @override
  supabase.Session? get currentSession => session;
  @override
  Stream<supabase.AuthState> get onAuthStateChange => events.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #signUp) {
      signupCalls++;
      if (signupError != null) {
        return Future<supabase.AuthResponse>.error(signupError!);
      }
      session = signupHasSession ? _FixtureSession(owner) : null;
      return Future<supabase.AuthResponse>.value(
        supabase.AuthResponse(session: session, user: owner),
      );
    }
    if (invocation.memberName == #signInWithPassword) {
      signinCalls++;
      signinEmail = invocation.namedArguments[#email] as String;
      session = _FixtureSession(owner);
      return Future<supabase.AuthResponse>.value(
        supabase.AuthResponse(session: session, user: owner),
      );
    }
    throw StateError('Unexpected fixture Auth operation.');
  }
}

class _Client extends Fake implements supabase.SupabaseClient {
  _Client(this.auth);
  @override
  final supabase.GoTrueClient auth;
}

void _expectAuthPage(WidgetTester tester, GoRouter router) {
  // The URL-information provider may retain /home after an imperative push.
  // GoRouter.state represents the top route, including pushed pages.
  expect(router.state.uri.path, '/auth');
  final screen = find.byType(AuthScreen);
  expect(screen, findsOneWidget);
  expect(ModalRoute.of(tester.element(screen))?.isCurrent, isTrue);
}

Future<({AuthService service, _MemoryStorage storage, GoRouter router})> _mount(
  WidgetTester tester,
  _AuthProvider provider,
) async {
  final storage = _MemoryStorage();
  final service = AuthService(
    client: _Client(provider),
    secureStorage: storage,
  );
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => context.push('/auth'),
              child: const Text('Open account'),
            ),
          ),
        ),
      ),
      GoRoute(path: '/auth', builder: (_, state) => const AuthScreen()),
    ],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
    service.dispose();
    await provider.events.close();
  });
  await service.initialize();
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthService>.value(
      value: service,
      child: MaterialApp.router(theme: ThemeData.dark(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open account'));
  await tester.pumpAndSettle();
  _expectAuthPage(tester, router);
  expect(tester.takeException(), isNull);
  return (service: service, storage: storage, router: router);
}

Future<void> _submitSignup(WidgetTester tester) async {
  await tester.tap(find.text('Create Account'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const Key('auth_email')),
    'owner@example.com',
  );
  await tester.enterText(
    find.byKey(const Key('auth_password')),
    'password-fixture',
  );
  await tester.ensureVisible(find.byKey(const Key('auth_submit')));
  await tester.tap(find.byKey(const Key('auth_submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders brand hero, input fields, and tab toggles', (
    tester,
  ) async {
    await _mount(tester, _AuthProvider());

    expect(find.text('Nimmy OS Account'), findsOneWidget);
    expect(find.text('Sign In'), findsWidgets);
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Continue in Local-Only Mode'), findsOneWidget);
  });

  testWidgets('switches to Create Account and shows Full Name input', (
    tester,
  ) async {
    final provider = _AuthProvider();
    await _mount(tester, provider);
    expect(find.text('Full Name'), findsNothing);

    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();

    expect(find.text('Full Name'), findsOneWidget);
    expect(find.text('Forgot password?'), findsNothing);
    expect(provider.signupCalls, 0);
    expect(provider.signinCalls, 0);
  });

  testWidgets(
    'shows validation errors on empty submission without contacting Auth',
    (tester) async {
      final provider = _AuthProvider();
      final fixture = await _mount(tester, provider);

      await tester.ensureVisible(find.byKey(const Key('auth_submit')));
      await tester.tap(find.byKey(const Key('auth_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Email address is required.'), findsOneWidget);
      expect(
        find.text('Password must be at least 6 characters.'),
        findsOneWidget,
      );
      expect(provider.signupCalls, 0);
      expect(provider.signinCalls, 0);
      _expectAuthPage(tester, fixture.router);
    },
  );

  testWidgets(
    'shows validation error on short password without contacting Auth',
    (tester) async {
      final provider = _AuthProvider();
      final fixture = await _mount(tester, provider);
      await tester.enterText(
        find.byKey(const Key('auth_email')),
        'owner@example.com',
      );
      await tester.enterText(find.byKey(const Key('auth_password')), '123');

      await tester.ensureVisible(find.byKey(const Key('auth_submit')));
      await tester.tap(find.byKey(const Key('auth_submit')));
      await tester.pumpAndSettle();

      expect(
        find.text('Password must be at least 6 characters.'),
        findsOneWidget,
      );
      expect(provider.signupCalls, 0);
      expect(provider.signinCalls, 0);
      _expectAuthPage(tester, fixture.router);
    },
  );

  testWidgets(
    'confirmation stays on Sign In and supports manual return then login',
    (tester) async {
      final provider = _AuthProvider();
      final fixture = await _mount(tester, provider);

      await _submitSignup(tester);

      expect(provider.signupCalls, 1);
      expect(provider.signinCalls, 0);
      _expectAuthPage(tester, fixture.router);
      expect(
        find.byKey(const Key('auth_confirmation_required')),
        findsOneWidget,
      );
      expect(
        find.textContaining('If a confirmation email arrives'),
        findsOneWidget,
      );
      expect(find.text('Account created! Welcome to Nimmy.'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(fixture.service.isAuthenticated, isFalse);
      expect(fixture.service.accessToken, isNull);
      expect(fixture.storage.values, isEmpty);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('auth_email')))
            .controller!
            .text,
        'owner@example.com',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const Key('auth_password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.text('Full Name'), findsNothing);

      // Email verification happens outside the app. Returning does not itself
      // create a local session; an explicit successful password sign-in does.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fixture.service.isAuthenticated, isFalse);
      await tester.enterText(
        find.byKey(const Key('auth_password')),
        'password-fixture',
      );
      await tester.ensureVisible(find.byKey(const Key('auth_submit')));
      await tester.tap(find.byKey(const Key('auth_submit')));
      await tester.pumpAndSettle();

      expect(provider.signinCalls, 1);
      expect(provider.signinEmail, 'owner@example.com');
      expect(fixture.service.isAuthenticated, isTrue);
      expect(fixture.storage.values['nimmy_auth_restore_state'], 'ready');
      expect(fixture.router.state.uri.path, '/home');
      expect(find.byType(AuthScreen), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('signup with a saved session closes the account screen', (
    tester,
  ) async {
    final provider = _AuthProvider()..signupHasSession = true;
    final fixture = await _mount(tester, provider);

    await _submitSignup(tester);

    expect(provider.signupCalls, 1);
    expect(fixture.service.isAuthenticated, isTrue);
    expect(fixture.service.accessToken, 'owner-access-fixture');
    expect(
      fixture.storage.values['nimmy_auth_refresh_token'],
      'owner-refresh-fixture',
    );
    expect(fixture.router.state.uri.path, '/home');
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.byKey(const Key('auth_confirmation_required')), findsNothing);
    expect(find.text('Account created. You are signed in.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rejected signup shows an error without claiming confirmation or login',
    (tester) async {
      final provider = _AuthProvider()
        ..signupError = StateError('Signup fixture unavailable.');
      final fixture = await _mount(tester, provider);

      await _submitSignup(tester);

      _expectAuthPage(tester, fixture.router);
      expect(
        find.textContaining('Signup fixture unavailable.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('auth_confirmation_required')), findsNothing);
      expect(find.text('Account created. You are signed in.'), findsNothing);
      expect(find.text('Full Name'), findsOneWidget);
      expect(fixture.service.isAuthenticated, isFalse);
      expect(fixture.storage.values, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
