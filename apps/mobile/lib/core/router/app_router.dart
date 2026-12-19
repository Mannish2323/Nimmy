import '../../features/missions/missions_screen.dart';
import '../../features/utilities/tools_screen.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/audit/audit_screen.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/bubble_studio/bubble_studio_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/control/master_control_screen.dart';
import '../../features/companion/companion_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/memory/memory_screen.dart';
import '../../features/more/more_screen.dart';
import '../../features/notes/notes_screen.dart';
import '../../features/onboarding/splash_screen.dart';
import '../../features/permissions/permission_center_screen.dart';
import '../../features/reminders/reminders_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/app_shell.dart';
import '../../features/tasks/tasks_screen.dart';
import '../../features/voice/voice_screen.dart';

class NimmyRouter {
  static final _rootNavigatorKey = GlobalKey<NavigatorState>();
  static final _shellNavigatorKey = GlobalKey<NavigatorState>();

  static final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/home',
    routes: [
      // Splash & onboarding (full-screen, outside shell)
      GoRoute(
        path: '/splash',
        pageBuilder: (context, state) =>
            NoTransitionPage(child: const SplashScreen()),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) =>
            NoTransitionPage(child: const OnboardingScreen()),
      ),

      // Shell routes with bottom navigation
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) => AppShell(
          showBottomNavigation: state.uri.path != '/control',
          child: child,
        ),
        routes: [
          _shellRoute('/home', const DashboardScreen()),
          // Keep the directory and its shell destinations on one navigator.
          // A root modal followed by a shell push would mount the same shell
          // navigator a second time and break both page keys and Back history.
          _modalRoute(
            '/control',
            const MasterControlScreen(),
            parentNavigatorKey: _shellNavigatorKey,
          ),
          GoRoute(
            path: '/tasks',
            pageBuilder: (context, state) => NoTransitionPage(
              key: state.pageKey,
              child: TasksScreen(
                initialTab: ProductivityTab.fromQuery(
                  state.uri.queryParameters['tab'],
                ),
              ),
            ),
          ),
          _shellRoute('/calendar', const CalendarScreen()),
          _shellRoute('/memory', const MemoryScreen()),
          _shellRoute('/more', const MoreScreen()),
        ],
      ),

      // Magic tools (modal for now, can be promoted to shell later)
      GoRoute(
        path: '/magic-tools',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const MagicToolsScreen(),
          transitionDuration: const Duration(milliseconds: 280),
          reverseTransitionDuration: const Duration(milliseconds: 220),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.035),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            );
          },
        ),
      ),

      GoRoute(
        path: '/voice',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (_, state) => VoiceScreen(
          launchRequest: state.extra is VoiceLaunchRequest
              ? state.extra as VoiceLaunchRequest
              : null,
          compose: state.uri.queryParameters['compose'],
          cloudVoice: state.uri.queryParameters['transport'] == 'livekit',
        ),
      ),
      _modalRoute('/reminders', const RemindersScreen()),
      _modalRoute('/audit', const AuditScreen()),
      _modalRoute('/permissions', const PermissionCenterScreen()),
      _modalRoute('/notes', const NotesScreen()),
      _modalRoute('/bubble-studio', const BubbleStudioScreen()),
      _modalRoute('/companion', const CompanionScreen()),
      GoRoute(
        path: '/missions',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (_, state) =>
            MissionsScreen(draft: state.uri.queryParameters['draft']),
      ),
      for (final tool in UtilityTool.values)
        _modalRoute('/tools/${tool.name}', ToolsScreen(tool: tool)),
      _modalRoute('/settings', const SettingsScreen()),
      _modalRoute('/auth', const AuthScreen()),
    ],
  );

  static GoRoute _shellRoute(String path, Widget child) {
    return GoRoute(
      path: path,
      pageBuilder: (context, state) =>
          NoTransitionPage(key: state.pageKey, child: child),
    );
  }

  static GoRoute _modalRoute(
    String path,
    Widget child, {
    GlobalKey<NavigatorState>? parentNavigatorKey,
  }) {
    return GoRoute(
      path: path,
      parentNavigatorKey: parentNavigatorKey ?? _rootNavigatorKey,
      pageBuilder: (context, state) => CustomTransitionPage(
        key: state.pageKey,
        child: child,
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.035),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }
}
