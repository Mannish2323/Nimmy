import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/logging/nimmy_logger.dart';
import '../../core/theme/jadugar_theme.dart';
import '../nimmy_orb/nimmy_hydro_bubble_overlay.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.child,
    this.showBottomNavigation = true,
  });

  final Widget child;
  final bool showBottomNavigation;

  /// Bottom navigation destinations matching each route screen.
  static const _destinations = [
    (
      '/home',
      Icons.home_rounded,
      Icons.home_outlined,
      'Home',
      JadugarColors.magicalPurple,
    ),
    (
      '/tasks',
      Icons.check_circle_rounded,
      Icons.check_circle_outline_rounded,
      'Tasks',
      JadugarColors.lavender,
    ),
    (
      '/calendar',
      Icons.calendar_month_rounded,
      Icons.calendar_month_outlined,
      'Calendar',
      JadugarColors.goldenAccent,
    ),
    (
      '/memory',
      Icons.auto_awesome_rounded,
      Icons.auto_awesome_outlined,
      'Memory',
      JadugarColors.magicalPurple,
    ),
    (
      '/more',
      Icons.grid_view_rounded,
      Icons.grid_view_outlined,
      'More',
      JadugarColors.goldenAccent,
    ),
  ];

  int _selectedIndex(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    final index = _destinations.indexWhere((item) => path.startsWith(item.$1));
    return index < 0 ? 0 : index;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedIndex(context);
    return Scaffold(
      extendBody: selected != 0,
      body: !showBottomNavigation || selected == 0
          ? child
          : NimmyHydroBubbleOverlay(child: child),
      bottomNavigationBar: showBottomNavigation
          ? _NimmyBottomBar(
              selectedIndex: selected,
              onSelect: (index) {
                HapticFeedback.selectionClick();
                final target = _destinations[index].$1;
                NimmyLogger.debug(
                  'Navigating to destination: $target',
                  category: LogCategory.ui,
                );
                context.go(target);
              },
            )
          : null,
    );
  }
}

class _NimmyBottomBar extends StatelessWidget {
  const _NimmyBottomBar({required this.selectedIndex, required this.onSelect});

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final home = selectedIndex == 0;
    final tint = home ? const Color(0xffc9b7ff) : JadugarColors.parchmentInk;
    final muted = home ? const Color(0xff9996a9) : JadugarColors.parchmentMuted;
    return Material(
      color: home ? const Color(0xff15151e) : JadugarColors.creamPaper,
      shape: Border(
        top: BorderSide(
          color: home ? const Color(0xff2b2937) : JadugarColors.lavender,
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Row(
            children: List.generate(AppShell._destinations.length, (index) {
              final item = AppShell._destinations[index];
              final active = selectedIndex == index;
              return Expanded(
                child: InkResponse(
                  onTap: () => onSelect(index),
                  radius: 28,
                  child: Semantics(
                    selected: active,
                    label: item.$4,
                    child: Column(
                      mainAxisSize: MainAxisSize.max,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedSwitcher(
                          duration: JadugarDurations.fast,
                          child: Icon(
                            active ? item.$2 : item.$3,
                            key: ValueKey(active),
                            color: active ? tint : muted,
                            size: 22,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.$4,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: home ? 'Roboto' : null,
                            fontWeight: active
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: active ? tint : muted,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Bottom navigation destination color for compatibility
/// All colors now sourced from JadugarTheme
