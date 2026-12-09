import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/theme/jadugar_theme.dart';
import '../../models/audit_event.dart';
import '../../models/reminder.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final now = DateTime.now();

    return SafeArea(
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
            _OrbHero(controller: controller),
            const SizedBox(height: JadugarSpacing.xl),
            _QuickActions(isLocalOnly: controller.isLocalOnly),
            const SizedBox(height: JadugarSpacing.xl),
            Text(
              'Today at a glance',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: JadugarSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: _MetricCard(
                    value: '${controller.pendingReminderCount}',
                    label: 'Reminders',
                    color: JadugarColors.goldenAccent,
                    icon: Icons.alarm_rounded,
                  ),
                ),
                const SizedBox(width: JadugarSpacing.sm),
                Expanded(
                  child: _MetricCard(
                    value: '${controller.memories.length}',
                    label: 'Memories',
                    color: JadugarColors.lavender,
                    icon: Icons.auto_awesome_rounded,
                  ),
                ),
                const SizedBox(width: JadugarSpacing.sm),
                Expanded(
                  child: _MetricCard(
                    value: '${controller.auditEvents.length}',
                    label: 'Actions',
                    color: JadugarColors.goldenAccent,
                    icon: Icons.bolt_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: JadugarSpacing.xl),
            _NextUp(reminder: controller.nextReminder),
            const SizedBox(height: JadugarSpacing.xl),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Recent activity',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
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
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final greeting = switch (now.hour) {
      < 12 => 'Good morning',
      < 17 => 'Good afternoon',
      _ => 'Good evening',
    };
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('EEEE, d MMMM').format(now),
                style: Theme.of(context).textTheme.bodyMedium,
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

class _OrbHero extends StatelessWidget {
  const _OrbHero({required this.controller});

  final NimmyController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      decoration: glowBox(
        glowColor: JadugarColors.purpleGlow,
        radius: 36,
        surfaceColor: JadugarColors.creamPaper,
        borderRadius: BorderRadius.circular(JadugarRadius.hero),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const MagicalStatusBadge(
                label: 'JADUGAR OS • MAGICAL',
                color: JadugarColors.magicalPurple,
                icon: Icons.circle,
              ),
              MagicalStatusBadge(
                label: controller.isLocalOnly
                    ? 'LOCAL REALM'
                    : 'CLOUD REALM',
                color: controller.isLocalOnly
                    ? JadugarColors.goldenAccent
                    : JadugarColors.lavender,
                icon: controller.isLocalOnly
                    ? Icons.cloud_off_outlined
                    : Icons.cloud_done_outlined,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Stack(
            alignment: Alignment.center,
            children: [
              MagicalStarsBackground(starCount: 6),
              MagicalVoiceOrb(
                size: 200,
                state: controller.orbState,
                onTap: () => context.push('/voice'),
                audioLevel: 0.3,
              ),
              Positioned(
                top: 200 * 0.5,
                child: NimmyMascot(
                  expression: JadugarMascotExpression.happy,
                  pose: JadugarMascotPose.holdingWand,
                  size: 100,
                  animating: controller.orbState == NimmyOrbState.listening ||
                      controller.orbState == NimmyOrbState.speaking,
                  onTap: () => context.push('/voice'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Hey, I’m Nimmy.',
            style: JadugarTypography.brandMedium,
          ),
          const SizedBox(height: JadugarSpacing.xs),
          Text(
            'Say “Hey Nimmy” to awaken the magic',
            textAlign: TextAlign.center,
            style: JadugarTypography.incantation,
          ),
          const SizedBox(height: JadugarSpacing.md),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => context.push('/voice'),
                  style: FilledButton.styleFrom(
                    elevation: 4,
                    shadowColor: JadugarColors.purpleGlow,
                  ),
                  icon: const Icon(
                    Icons.mic_rounded,
                    color: JadugarColors.midnightPurple,
                  ),
                  label: const Text(
                    'Ask Nimmy',
                    style: TextStyle(
                      color: JadugarColors.midnightPurple,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: JadugarSpacing.sm),
              OutlinedButton.icon(
                onPressed: () => context.push('/bubble-studio'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(
                    color: JadugarColors.magicalPurple,
                    width: 2,
                  ),
                  foregroundColor: JadugarColors.magicalPurple,
                ),
                icon: const Icon(
                  Icons.palette_outlined,
                  color: JadugarColors.magicalPurple,
                ),
                label: const Text(
                  'Studio',
                  style: TextStyle(
                    color: JadugarColors.magicalPurple,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.isLocalOnly});

  final bool isLocalOnly;

  @override
  Widget build(BuildContext context) {
    final actions = [
      ('Voice', Icons.mic_rounded, '/voice', JadugarColors.magicalPurple),
      ('Studio', Icons.palette_outlined, '/bubble-studio', const Color(0xFF38BDF8)),
      ('Reminders', Icons.alarm_rounded, '/reminders', JadugarColors.lavender),
      ('Timeline', Icons.history_rounded, '/audit', JadugarColors.goldenAccent),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Quick actions',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: JadugarSpacing.sm),
        Row(
          children: actions
              .map(
                (item) => Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: item == actions.last ? 0 : JadugarSpacing.xs,
                    ),
                    child: InkWell(
                      onTap: () => context.push(item.$3),
                      borderRadius: BorderRadius.circular(JadugarRadius.md),
                      child: FoldedPaperCard(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        surfaceColor: JadugarColors.creamPaper,
                        border: Border.all(
                          color: item.$4.withValues(alpha: 0.3),
                          width: 1.5,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              item.$2,
                              color: item.$4,
                              size: 22,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.$1,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: JadugarColors.midnightPurple,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.value,
    required this.label,
    required this.color,
    required this.icon,
  });

  final String value;
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return FoldedPaperCard(
      padding: const EdgeInsets.all(JadugarSpacing.sm),
      surfaceColor: JadugarColors.creamPaper,
      border: Border.all(
        color: color.withValues(alpha: 0.3),
        width: 1.5,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: JadugarSpacing.sm),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: JadugarColors.midnightPurple,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: JadugarColors.parchmentMuted,
                ),
          ),
        ],
      ),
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
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: JadugarColors.midnightPurple,
                          ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      reminder == null
                          ? 'Ask Nimmy to create your first reminder.'
                          : DateFormat(
                              'EEE, d MMM • h:mm a',
                            ).format(reminder!.scheduledAt.toLocal()),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: JadugarColors.parchmentMuted,
                          ),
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
              style: TextStyle(
                color: JadugarColors.parchmentMuted,
              ),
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
              color: successful ? JadugarColors.lavender : JadugarColors.goldenAccent,
              size: 22,
            ),
            const SizedBox(width: JadugarSpacing.sm),
            Expanded(
              child: Text(
                event.toolName.replaceAll('_', ' '),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: JadugarColors.midnightPurple,
                    ),
              ),
            ),
            Text(
              DateFormat('h:mm a').format(event.createdAt.toLocal()),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: JadugarColors.parchmentMuted,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}