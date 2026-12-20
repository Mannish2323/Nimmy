import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../models/audit_event.dart';
import '../../services/auth/auth_service.dart';
import '../voice/voice_screen.dart';
import '../voice/hands_free_switch.dart';
import 'jelly_hero.dart';

const _ink = Color(0xff101016);
const _lavender = Color(0xffc9b7ff);
const _secondary = Color(0xffb0adbf);
const _line = Color(0xff302f3b);

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final preferences = context.watch<CompanionSettingsController?>()?.config;
    final auth = context.watch<AuthService>();
    final name = auth.isAuthenticated
        ? auth.currentUser.displayName?.trim()
        : null;
    final now = DateTime.now();
    final compact = MediaQuery.sizeOf(context).height < 670;
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final missions = controller.projects.where(
      (p) => p.icon == 'mission' && !p.isArchived,
    );
    final ids = missions.map((p) => p.id).toSet();
    final steps = controller.tasks.where((t) => ids.contains(t.projectId));
    final reminder = controller.nextReminder;
    void talk() => context.push('/voice', extra: VoiceLaunchRequest());

    final theme = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: _lavender,
        onPrimary: Color(0xff20143c),
        surface: _ink,
        onSurface: Color(0xfff5f3fc),
        onSurfaceVariant: _secondary,
        outline: _line,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: const Color(0xffe7e3f7),
          minimumSize: const Size.square(48),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.zero,
        iconColor: _secondary,
        minLeadingWidth: 20,
        subtitleTextStyle: TextStyle(
          color: _secondary,
          fontSize: 13,
          fontFamily: 'Roboto',
          height: 1.5,
        ),
      ),
    );
    return Theme(
      data: theme,
      child: Material(
        color: _ink,
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: RefreshIndicator(
                color: _lavender,
                onRefresh: controller.refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(22, 10, 22, 36),
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'nimmy ✦',
                            style: TextStyle(
                              fontSize: 24,
                              fontFamilyFallback: ['Noto Sans Symbols 2'],
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1,
                              color: _lavender,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('home_master_control'),
                          tooltip: 'Master Control',
                          onPressed: () => context.push('/control'),
                          icon: const Icon(
                            Icons.dashboard_customize_outlined,
                            size: 21,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Settings',
                          onPressed: () => context.push('/settings'),
                          icon: const Icon(Icons.tune_rounded, size: 23),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 6 : 22),
                    Text(
                      DateFormat('EEEE, d MMMM').format(now),
                      style: const TextStyle(
                        color: _secondary,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      name == null || name.isEmpty
                          ? greeting
                          : '$greeting, $name',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -1.25,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    JellyHero(
                      state: controller.orbState,
                      powerSave:
                          (preferences?.batterySaverAnimation ?? false) ||
                          !(preferences?.bounceEnabled ?? true),
                      onCompanion: () => context.push('/companion'),
                      onStudio: () => context.push('/bubble-studio'),
                    ),
                    const SizedBox(height: 4),
                    const HandsFreeSwitch(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('shell_orb_button'),
                            onPressed: talk,
                            icon: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 24,
                            ),
                            label: const Text(
                              'Talk to Nimmy',
                              textAlign: TextAlign.center,
                            ),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 14,
                              ),
                              minimumSize: const Size(0, 58),
                              textStyle: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                fontFamily: 'Roboto',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filled(
                          tooltip: 'Type a message',
                          onPressed: () => context.push('/voice?compose=text'),
                          icon: const Icon(Icons.keyboard_alt_outlined),
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(58),
                            backgroundColor: const Color(0xff282735),
                            foregroundColor: const Color(0xffeeeafa),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: compact ? 16 : 32),
                    const _SectionTitle('Next up'),
                    const SizedBox(height: 8),
                    ListTile(
                      leading: const Icon(
                        Icons.alarm_rounded,
                        color: _lavender,
                      ),
                      title: Text(reminder?.title ?? 'Nothing scheduled'),
                      subtitle: reminder == null
                          ? null
                          : Text(
                              DateFormat(
                                'EEE, d MMM • h:mm a',
                              ).format(reminder.scheduledAt.toLocal()),
                            ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push(
                        reminder == null
                            ? '/voice?compose=reminder'
                            : '/reminders',
                      ),
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              context.push('/voice?compose=reminder'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add reminder'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              context.push('/voice?compose=memory'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          icon: const Icon(Icons.bookmark_border, size: 17),
                          label: const Text('Save memory'),
                        ),
                      ],
                    ),
                    const Divider(height: 34, color: _line),
                    ListTile(
                      leading: const Icon(
                        Icons.flag_outlined,
                        color: _lavender,
                      ),
                      title: const Text('Missions'),
                      subtitle: Text(
                        missions.isEmpty
                            ? 'Create your first mission'
                            : '${missions.length} missions · ${steps.where((t) => t.isCompleted).length}/${steps.length} steps complete',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/missions'),
                    ),
                    const Divider(height: 34, color: _line),
                    Row(
                      children: [
                        const Expanded(child: _SectionTitle('Recent activity')),
                        TextButton(
                          onPressed: () => context.push('/audit'),
                          child: const Text('View all'),
                        ),
                      ],
                    ),
                    if (controller.auditEvents.isEmpty)
                      const Text(
                        'No actions yet',
                        style: TextStyle(color: _secondary),
                      )
                    else
                      for (final event in controller.auditEvents.take(3))
                        ListTile(
                          leading: Icon(
                            event.status == AuditStatus.executed
                                ? Icons.check_circle_outline
                                : Icons.history,
                          ),
                          title: Text(event.toolName.replaceAll('_', ' ')),
                          subtitle: Text(event.status.name),
                          trailing: Text(
                            DateFormat(
                              'h:mm a',
                            ).format(event.createdAt.toLocal()),
                          ),
                          onTap: () => context.push('/audit'),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w600,
      letterSpacing: -.45,
    ),
  );
}
