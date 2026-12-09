import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_theme.dart';
import '../models/tool_action.dart';
import 'glow_button.dart';
import 'status_badge.dart';

enum ConfirmationDecision { confirm, edit, cancel }

Future<ConfirmationDecision?> showNimmyConfirmationSheet(
  BuildContext context,
  ToolProposal proposal,
) {
  return showModalBottomSheet<ConfirmationDecision>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ConfirmationSheet(proposal: proposal),
  );
}

class ConfirmationSheet extends StatelessWidget {
  const ConfirmationSheet({super.key, required this.proposal});

  final ToolProposal proposal;

  bool get _isDestructive => switch (proposal.intent) {
    NimmyIntent.deleteTask ||
    NimmyIntent.deleteCalendarEvent ||
    NimmyIntent.deleteReminder => true,
    _ => false,
  };

  (String, IconData) _confirmActionMeta() {
    return switch (proposal.intent) {
      NimmyIntent.saveMemory => ('Save memory', Icons.bookmark_add_rounded),
      NimmyIntent.createReminder => ('Create reminder', Icons.alarm_add_rounded),
      NimmyIntent.rescheduleReminder => ('Reschedule reminder', Icons.update_rounded),
      NimmyIntent.deleteReminder => ('Delete reminder', Icons.delete_outline_rounded),
      NimmyIntent.createTask => ('Create task', Icons.add_task_rounded),
      NimmyIntent.editTask => ('Update task', Icons.edit_note_rounded),
      NimmyIntent.completeTask => ('Complete task', Icons.task_alt_rounded),
      NimmyIntent.rescheduleTask => ('Reschedule task', Icons.schedule_rounded),
      NimmyIntent.deleteTask => ('Delete task', Icons.delete_outline_rounded),
      NimmyIntent.createCalendarEvent => ('Schedule event', Icons.event_available_rounded),
      NimmyIntent.editCalendarEvent => ('Update event', Icons.edit_calendar_rounded),
      NimmyIntent.rescheduleCalendarEvent => ('Reschedule event', Icons.event_repeat_rounded),
      NimmyIntent.deleteCalendarEvent => ('Delete event', Icons.event_busy_rounded),
      NimmyIntent.createNote => ('Save note', Icons.note_add_rounded),
      NimmyIntent.launchApp => ('Open app', Icons.open_in_new_rounded),
      NimmyIntent.unknown => ('Confirm action', Icons.check_circle_outline_rounded),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (confirmLabel, confirmIcon) = _confirmActionMeta();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        NimmySpacing.lg,
        NimmySpacing.xs,
        NimmySpacing.lg,
        NimmySpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusBadge(
            label: _isDestructive ? 'DESTRUCTIVE ACTION' : 'CONFIRMATION REQUIRED',
            color: _isDestructive ? NimmyColors.red : NimmyColors.amber,
            icon: _isDestructive ? Icons.warning_amber_rounded : Icons.shield_outlined,
          ),
          const SizedBox(height: NimmySpacing.md),
          Text(
            'Here’s what I understood',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: NimmySpacing.xs),
          Text(
            'Nimmy will only perform this action after you confirm.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: NimmySpacing.lg),
          _ProposalPreview(proposal: proposal),
          const SizedBox(height: NimmySpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(context, ConfirmationDecision.cancel),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: NimmySpacing.sm),
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(context, ConfirmationDecision.edit),
                  child: const Text('Edit'),
                ),
              ),
            ],
          ),
          const SizedBox(height: NimmySpacing.sm),
          SizedBox(
            width: double.infinity,
            child: GlowButton(
              label: confirmLabel,
              icon: confirmIcon,
              onPressed: () =>
                  Navigator.pop(context, ConfirmationDecision.confirm),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProposalPreview extends StatelessWidget {
  const _ProposalPreview({required this.proposal});

  final ToolProposal proposal;

  @override
  Widget build(BuildContext context) {
    final input = proposal.input;
    final rows = <(String, String)>[];
    switch (input) {
      case CreateReminderInput():
        final local = input.scheduledAt.toLocal();
        rows.add(('Action', 'Create reminder'));
        rows.add(('Title', input.title));
        rows.add(('Date', DateFormat('EEE, d MMM yyyy').format(local)));
        rows.add(('Time', DateFormat('h:mm a').format(local)));
        rows.add(('Timezone', input.timezone));
        if (input.recurrence != null) rows.add(('Repeat', input.recurrence!));
      case RescheduleReminderInput():
        final local = input.scheduledAt.toLocal();
        rows.add(('Action', 'Reschedule reminder'));
        rows.add(('New date', DateFormat('EEE, d MMM yyyy').format(local)));
        rows.add(('New time', DateFormat('h:mm a').format(local)));
        if (input.reason != null) rows.add(('Reason', input.reason!));
      case DeleteReminderInput():
        rows.add(('Action', 'Delete reminder'));
        rows.add(('ID', input.id));
      case SaveMemoryInput():
        rows.add(('Action', 'Save memory'));
        rows.add(('Memory', input.content));
        rows.add(('Category', input.category.name));
        rows.add(('Importance', input.importance.name));
      case CreateTaskInput():
        rows.add(('Action', 'Create task'));
        rows.add(('Title', input.title));
        rows.add(('Priority', input.priority.name.toUpperCase()));
        if (input.dueDate != null) {
          rows.add(('Due', DateFormat('EEE, d MMM • h:mm a').format(input.dueDate!.toLocal())));
        }
      case EditTaskInput():
        rows.add(('Action', 'Edit task'));
        if (input.title != null) rows.add(('Title', input.title!));
        if (input.priority != null) rows.add(('Priority', input.priority!.name.toUpperCase()));
      case CompleteTaskInput():
        rows.add(('Action', 'Complete task'));
        rows.add(('Task ID', input.taskId));
      case DeleteTaskInput():
        rows.add(('Action', 'Delete task'));
        rows.add(('Task ID', input.taskId));
      case RescheduleTaskInput():
        rows.add(('Action', 'Reschedule task'));
        rows.add(('Due', DateFormat('EEE, d MMM • h:mm a').format(input.newDueDate.toLocal())));
        if (input.reason != null) rows.add(('Reason', input.reason!));
      case CreateCalendarEventInput():
        final local = input.startTime.toLocal();
        rows.add(('Action', 'Schedule event'));
        rows.add(('Title', input.title));
        rows.add(('Type', input.eventType.name));
        rows.add(('Start', DateFormat('EEE, d MMM • h:mm a').format(local)));
        if (input.location != null) rows.add(('Location', input.location!));
      case EditCalendarEventInput():
        rows.add(('Action', 'Edit event'));
        if (input.title != null) rows.add(('Title', input.title!));
      case RescheduleCalendarEventInput():
        rows.add(('Action', 'Reschedule event'));
        rows.add(('Start', DateFormat('EEE, d MMM • h:mm a').format(input.startTime.toLocal())));
      case DeleteCalendarEventInput():
        rows.add(('Action', 'Delete event'));
        rows.add(('Event ID', input.id));
      case CreateNoteInput():
        rows.add(('Action', 'Save note'));
        if (input.title.isNotEmpty) rows.add(('Title', input.title));
        rows.add(('Content', input.content));
      case LaunchAppInput():
        rows.add(('Action', 'Open app'));
        rows.add(('App', input.appName));
        rows.add(('Package', input.packageName));
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(NimmySpacing.md),
      decoration: BoxDecoration(
        color: NimmyColors.surfaceRaised,
        borderRadius: BorderRadius.circular(NimmyRadius.lg),
        border: Border.all(color: NimmyColors.borderBright),
      ),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(
                        row.$1,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        row.$2,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}
