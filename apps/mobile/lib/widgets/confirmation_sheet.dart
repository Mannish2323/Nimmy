import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_theme.dart';
import '../models/tool_action.dart';
import 'glow_button.dart';
import 'status_badge.dart';

enum ConfirmationDecision { confirm, edit, cancel }

Future<ConfirmationDecision?> showNimmyConfirmationSheet(
  BuildContext context,
  ToolProposal proposal, {
  WidgetBuilder? voiceApprovalBuilder,
}) {
  return showModalBottomSheet<ConfirmationDecision>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ConfirmationSheet(
      proposal: proposal,
      voiceApprovalBuilder: voiceApprovalBuilder,
    ),
  );
}

class ConfirmationSheet extends StatelessWidget {
  const ConfirmationSheet({
    super.key,
    required this.proposal,
    this.voiceApprovalBuilder,
  });

  final ToolProposal proposal;
  final WidgetBuilder? voiceApprovalBuilder;

  bool get _isDestructive => switch (proposal.intent) {
    NimmyIntent.deleteTask ||
    NimmyIntent.deleteCalendarEvent ||
    NimmyIntent.deleteReminder => true,
    _ => false,
  };

  (String, IconData) _confirmActionMeta() {
    return switch (proposal.intent) {
      NimmyIntent.saveMemory => ('Save memory', Icons.bookmark_add_rounded),
      NimmyIntent.createReminder => (
        'Create reminder',
        Icons.alarm_add_rounded,
      ),
      NimmyIntent.rescheduleReminder => (
        'Reschedule reminder',
        Icons.update_rounded,
      ),
      NimmyIntent.deleteReminder => (
        'Delete reminder',
        Icons.delete_outline_rounded,
      ),
      NimmyIntent.createTask => ('Create task', Icons.add_task_rounded),
      NimmyIntent.editTask => ('Update task', Icons.edit_note_rounded),
      NimmyIntent.completeTask => ('Complete task', Icons.task_alt_rounded),
      NimmyIntent.rescheduleTask => ('Reschedule task', Icons.schedule_rounded),
      NimmyIntent.deleteTask => ('Delete task', Icons.delete_outline_rounded),
      NimmyIntent.createCalendarEvent => (
        'Schedule event',
        Icons.event_available_rounded,
      ),
      NimmyIntent.editCalendarEvent => (
        'Update event',
        Icons.edit_calendar_rounded,
      ),
      NimmyIntent.rescheduleCalendarEvent => (
        'Reschedule event',
        Icons.event_repeat_rounded,
      ),
      NimmyIntent.deleteCalendarEvent => (
        'Delete event',
        Icons.event_busy_rounded,
      ),
      NimmyIntent.createNote => ('Save note', Icons.note_add_rounded),
      NimmyIntent.launchApp => ('Open app', Icons.open_in_new_rounded),
      NimmyIntent.unknown => (
        'Confirm action',
        Icons.check_circle_outline_rounded,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (confirmLabel, confirmIcon) = _confirmActionMeta();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .88,
      ),
      child: SingleChildScrollView(
        child: Padding(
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
                label: _isDestructive
                    ? 'DESTRUCTIVE ACTION'
                    : 'CONFIRMATION REQUIRED',
                color: _isDestructive ? NimmyColors.red : NimmyColors.amber,
                icon: _isDestructive
                    ? Icons.warning_amber_rounded
                    : Icons.shield_outlined,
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
              if (voiceApprovalBuilder != null) voiceApprovalBuilder!(context),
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
        ),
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
    String date(DateTime value) =>
        DateFormat('EEE, d MMM yyyy • h:mm a').format(value.toLocal());
    void optional(String label, String? value) {
      if (value != null) rows.add((label, value.isEmpty ? '(empty)' : value));
    }

    switch (input) {
      case CreateReminderInput():
        rows.addAll([
          ('Action', 'Create reminder'),
          ('Title', input.title),
          ('Date / time', date(input.scheduledAt)),
          ('Timezone', input.timezone),
        ]);
        optional('Repeat', input.recurrence);
        optional('Notes', input.notes);
      case RescheduleReminderInput():
        rows.addAll([
          ('Action', 'Reschedule reminder'),
          ('Reminder ID', input.id),
          ('New date / time', date(input.scheduledAt)),
        ]);
        optional('Reason', input.reason);
      case DeleteReminderInput():
        rows.addAll([('Action', 'Delete reminder'), ('Reminder ID', input.id)]);
      case SaveMemoryInput():
        rows.addAll([
          ('Action', 'Save memory'),
          ('Memory', input.content),
          ('Category', input.category.name),
          ('Importance', input.importance.name),
        ]);
        optional('Source', input.sourceReference);
      case CreateTaskInput():
        rows.addAll([
          ('Action', 'Create task'),
          ('Title', input.title),
          ('Priority', input.priority.name),
          ('Timezone', input.timezone),
        ]);
        if (input.dueDate != null) rows.add(('Due', date(input.dueDate!)));
        optional('Project ID', input.projectId);
        optional('Description', input.description);
        optional('Repeat', input.recurrence);
        if (input.tags.isNotEmpty) rows.add(('Tags', input.tags.join(', ')));
      case EditTaskInput():
        rows.addAll([('Action', 'Edit task'), ('Task ID', input.taskId)]);
        optional('Title', input.title);
        optional('Priority', input.priority?.name);
        if (input.dueDate != null) rows.add(('Due', date(input.dueDate!)));
        optional('Description', input.description);
        optional('Project ID', input.projectId);
        if (input.tags != null) {
          rows.add((
            'Tags',
            input.tags!.isEmpty ? '(clear tags)' : input.tags!.join(', '),
          ));
        }
      case CompleteTaskInput():
        rows.addAll([('Action', 'Complete task'), ('Task ID', input.taskId)]);
        if (input.completedAt != null) {
          rows.add(('Completed at', date(input.completedAt!)));
        }
      case DeleteTaskInput():
        rows.addAll([('Action', 'Delete task'), ('Task ID', input.taskId)]);
      case RescheduleTaskInput():
        rows.addAll([
          ('Action', 'Reschedule task'),
          ('Task ID', input.taskId),
          ('Due', date(input.newDueDate)),
        ]);
        optional('Reason', input.reason);
      case CreateCalendarEventInput():
        rows.addAll([
          ('Action', 'Schedule event'),
          ('Calendar', 'Nimmy internal calendar'),
          ('Title', input.title),
          ('Start', date(input.startTime)),
          ('All day', input.isAllDay ? 'Yes' : 'No'),
          ('Type', input.eventType.name),
        ]);
        if (input.endTime != null) rows.add(('End', date(input.endTime!)));
        optional('Description', input.description);
        optional('Location', input.location);
        optional('Color', input.colorHex);
        optional('Task ID', input.taskId);
      case EditCalendarEventInput():
        rows.addAll([
          ('Action', 'Edit event'),
          ('Calendar', 'Nimmy internal calendar'),
          ('Event ID', input.id),
        ]);
        optional('Title', input.title);
        if (input.startTime != null) {
          rows.add(('Start', date(input.startTime!)));
        }
        if (input.endTime != null) rows.add(('End', date(input.endTime!)));
        if (input.isAllDay != null) {
          rows.add(('All day', input.isAllDay! ? 'Yes' : 'No'));
        }
        optional('Type', input.eventType?.name);
        optional('Description', input.description);
        optional('Location', input.location);
        optional('Color', input.colorHex);
      case RescheduleCalendarEventInput():
        rows.addAll([
          ('Action', 'Reschedule event'),
          ('Calendar', 'Nimmy internal calendar'),
          ('Event ID', input.id),
          ('Start', date(input.startTime)),
        ]);
        if (input.endTime != null) rows.add(('End', date(input.endTime!)));
        optional('Reason', input.reason);
      case DeleteCalendarEventInput():
        rows.addAll([
          ('Action', 'Delete event'),
          ('Calendar', 'Nimmy internal calendar'),
          ('Event ID', input.id),
        ]);
      case CreateNoteInput():
        rows.addAll([
          ('Action', 'Save note'),
          ('Title', input.title),
          ('Content', input.content),
        ]);
      case LaunchAppInput():
        rows.addAll([
          ('Action', 'Open app'),
          ('App', input.appName),
          ('Package', input.packageName),
        ]);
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
