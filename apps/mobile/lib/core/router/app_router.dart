import '../../features/missions/missions_screen.dart';
import '../../features/utilities/tools_screen.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/audit/audit_screen.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/bubble_studio/bubble_studio_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/control/master_control_screen.dart';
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
  static final router = createRouter();

  // Each router owns its navigator keys. Separate app/test instances must not
  // reuse a navigator that is still mounted or has a pending transition.
  static GoRouter createRouter({String initialLocation = '/splash'}) {
    final rootNavigatorKey = GlobalKey<NavigatorState>();
    final shellNavigatorKey = GlobalKey<NavigatorState>();
    return GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: initialLocation,
      routes: [
        // Splash & onboarding (full-screen, outside shell)
        GoRoute(
          path: '/splash',
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: const SplashScreen(),
          ),
        ),
        GoRoute(
          path: '/onboarding',
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: const OnboardingScreen(),
          ),
        ),

        // Shell routes with bottom navigation
        ShellRoute(
          navigatorKey: shellNavigatorKey,
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            _shellRoute('/home', const DashboardScreen()),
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
            key: state.pageKey,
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

        GoRoute(path: '/voice', parentNavigatorKey: rootNavigatorKey,
          builder: (_, state) => VoiceScreen(compose: state.uri.queryParameters['compose'],
            cloudVoice: state.uri.queryParameters['transport'] == 'livekit')),
        _modalRoute('/reminders', const RemindersScreen()),
        _modalRoute('/control', const MasterControlScreen()),
        // A root modal must not push the same ShellRoute navigator onto itself.
        // These destinations reuse the real screens on separate root pages, so
        // Back can restore the existing Master Control search and scroll state.
        GoRoute(
          path: '/control/tasks',
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: Scaffold(
              appBar: AppBar(title: const Text('Productivity')),
              body: TasksScreen(
                initialTab: ProductivityTab.fromQuery(
                  state.uri.queryParameters['tab'],
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/control/calendar',
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: Scaffold(
              appBar: AppBar(title: const Text('Calendar')),
              body: const CalendarScreen(),
            ),
          ),
        ),
        GoRoute(
          path: '/control/memory',
          pageBuilder: (context, state) => NoTransitionPage(
            key: state.pageKey,
            child: Scaffold(
              appBar: AppBar(title: const Text('Memory')),
              body: const MemoryScreen(),
            ),
          ),
        ),
        _modalRoute('/audit', const AuditScreen()),
        _modalRoute('/permissions', const PermissionCenterScreen()),
        _modalRoute('/notes', const NotesScreen()),
        _modalRoute('/bubble-studio', const BubbleStudioScreen()),
        GoRoute(path: '/missions', parentNavigatorKey: rootNavigatorKey,
          builder: (_, state) => MissionsScreen(draft: state.uri.queryParameters['draft'])),
        for (final tool in UtilityTool.values)
          _modalRoute('/tools/${tool.name}', ToolsScreen(tool: tool)),
        _modalRoute('/settings', const SettingsScreen()),
        _modalRoute('/auth', const AuthScreen()),
      ],
    );
  }

  static GoRoute _shellRoute(String path, Widget child) {
    return GoRoute(
      path: path,
      pageBuilder: (context, state) => NoTransitionPage(key: state.pageKey, child: child),
    );
  }

  static GoRoute _modalRoute(String path, Widget child) {
    return GoRoute(
      path: path,
      // All _modalRoute callers are root-level routes.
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
