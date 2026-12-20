import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/theme/jadugar_theme.dart';
import '../../models/audit_event.dart';
import '../../models/reminder.dart';
import '../../widgets/paper_surface.dart';
import '../../services/auth/auth_service.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final now = DateTime.now();

    final missions = controller.projects.where(
      (p) => p.icon == 'mission' && !p.isArchived,
    );
    final ids = missions.map((p) => p.id).toSet();
    final steps = controller.tasks.where((t) => ids.contains(t.projectId));
    return PaperSurface(
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: JadugarColors.magicalPurple,
          onRefresh: controller.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              JadugarSpacing.lg,
              JadugarSpacing.lg,
              JadugarSpacing.lg,
              112,
            ),
            children: [
              _Header(now: now),
              const SizedBox(height: JadugarSpacing.xl),
              Image.asset(
                'assets/paper/envelope.webp',
                height: 188,
                excludeFromSemantics: true,
              ),
              FilledButton.icon(
                key: const Key('shell_orb_button'),
                onPressed: () => context.push('/voice'),
                icon: const Icon(Icons.mic_none),
                label: const Text('Talk to Nimmy'),
              ),
              const SizedBox(height: JadugarSpacing.sm),
              OutlinedButton.icon(
                key: const Key('home_master_control'),
                onPressed: () => context.push('/control'),
                icon: const Icon(Icons.dashboard_customize_outlined),
                label: const Text('Master Control'),
              ),
              const SizedBox(height: 24),
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Missions'),
                subtitle: Text(
                  missions.isEmpty
                      ? 'Create your first mission'
                      : '${missions.length} missions · ${steps.where((t) => t.isCompleted).length}/${steps.length} steps complete',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/missions'),
              ),
              _NextUp(reminder: controller.nextReminder),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceEvenly,
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.push('/voice?compose=reminder'),
                    icon: const Icon(Icons.notifications_none),
                    label: const Text('Add reminder'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/voice?compose=memory'),
                    icon: const Icon(Icons.bookmark_border),
                    label: const Text('Save memory'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Recent activity',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: JadugarSpacing.sm),
                  TextButton(
                    onPressed: () => context.push('/audit'),
                    child: const Text('View all'),
                  ),
                ],
              ),
              const SizedBox(height: JadugarSpacing.xs),
              if (controller.auditEvents.isEmpty)
                const _NoActivity()
              else
                ...controller.auditEvents.take(3).map(_ActivityTile.new),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final name = auth.isAuthenticated
        ? auth.currentUser.displayName?.trim()
        : null;
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Shaam mubarak';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'nimmy ✦',
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  color: PaperSurface.ink,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                name == null || name.isEmpty ? greeting : '$greeting, $name',
                style: const TextStyle(
                  fontFamily: 'serif',
                  fontSize: 36,
                  color: PaperSurface.ink,
                ),
              ),
            ],
          ),
        ),
        IconButton.filledTonal(
          tooltip: 'Settings',
          onPressed: () => context.push('/settings'),
          icon: const Icon(Icons.tune_rounded),
          style: IconButton.styleFrom(
            backgroundColor: JadugarColors.magicalPurple.withValues(alpha: 0.1),
            shape: const CircleBorder(),
          ),
        ),
      ],
    );
  }
}

class _NextUp extends StatelessWidget {
  const _NextUp({required this.reminder});

  final NimmyReminder? reminder;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Next up', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: JadugarSpacing.sm),
        FoldedPaperCard(
          onTap: reminder == null
              ? () => context.push('/voice')
              : () => context.push('/reminders'),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: JadugarColors.goldenAccent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(JadugarRadius.sm),
                  border: Border.all(
                    color: JadugarColors.goldenAccent.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.alarm_rounded,
                  color: JadugarColors.magicalPurple,
                ),
              ),
              const SizedBox(width: JadugarSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reminder?.title ?? 'Nothing scheduled',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: JadugarColors.midnightPurple),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      reminder == null
                          ? 'Ask Nimmy to create your first reminder.'
                          : DateFormat('EEE, d MMM • h:mm a')
                                .format(reminder!.scheduledAt.toLocal()),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: JadugarColors.parchmentMuted),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: JadugarColors.parchmentMuted,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NoActivity extends StatelessWidget {
  const _NoActivity();

  @override
  Widget build(BuildContext context) {
    return FoldedPaperCard(
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            color: JadugarColors.parchmentMuted,
          ),
          const SizedBox(width: JadugarSpacing.sm),
          Expanded(
            child: Text(
              'No actions yet. Your confirmed Nimmy actions will appear here.',
              style: TextStyle(color: JadugarColors.parchmentMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile(this.event);

  final AuditEvent event;

  @override
  Widget build(BuildContext context) {
    final successful = event.status == AuditStatus.executed;
    return Padding(
      padding: const EdgeInsets.only(bottom: JadugarSpacing.xs),
      child: FoldedPaperCard(
        padding: const EdgeInsets.all(JadugarSpacing.sm),
        surfaceColor: successful
            ? JadugarColors.creamPaper
            : JadugarColors.softPink.withValues(alpha: 0.15),
        border: Border.all(
          color: successful
              ? JadugarColors.lavender.withValues(alpha: 0.4)
              : JadugarColors.goldenAccent.withValues(alpha: 0.4),
          width: 1.5,
        ),
        child: Row(
          children: [
            Icon(
              successful ? Icons.check_circle_outline : Icons.pending_outlined,
              color: successful
                  ? JadugarColors.lavender
                  : JadugarColors.goldenAccent,
              size: 22,
            ),
            const SizedBox(width: JadugarSpacing.sm),
            Expanded(
              child: Text(
                event.toolName.replaceAll('_', ' '),
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: JadugarColors.midnightPurple),
              ),
            ),
            Text(
              DateFormat('h:mm a').format(event.createdAt.toLocal()),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: JadugarColors.parchmentMuted),
            ),
          ],
        ),
      ),
    );
  }
}
