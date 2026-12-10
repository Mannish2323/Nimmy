import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/tool_action.dart';
import '../core/theme/jadugar_theme.dart';
import 'paper_surface.dart';

class ReminderReview extends StatefulWidget {
  const ReminderReview({
    super.key,
    required this.input,
    this.voiceApprovalBuilder,
  });
  final CreateReminderInput input;
  final Widget Function(BuildContext, CreateReminderInput, bool Function())?
  voiceApprovalBuilder;

  @override
  State<ReminderReview> createState() => _ReminderReviewState();
}

class _ReminderReviewState extends State<ReminderReview> {
  int _reviewRevision = 0;
  late final title = TextEditingController(text: widget.input.title);
  late DateTime when = widget.input.scheduledAt.toLocal();

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> editDate() async {
    setState(() => _reviewRevision++);
    final date = await showDatePicker(
      context: context,
      initialDate: when,
      firstDate: DateTime(when.year - 1),
      lastDate: DateTime(when.year + 100),
    );
    if (date != null && mounted) {
      setState(() {
        when = DateTime(
          date.year,
          date.month,
          date.day,
          when.hour,
          when.minute,
        );
      });
    }
  }

  Future<void> editTime() async {
    setState(() => _reviewRevision++);
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(when),
    );
    if (time != null && mounted) {
      setState(() {
        when = DateTime(
          when.year,
          when.month,
          when.day,
          time.hour,
          time.minute,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final revision = _reviewRevision;
    final reviewedInput = CreateReminderInput(
      title: title.text.trim(),
      scheduledAt: when.toUtc(),
      timezone: widget.input.timezone,
      recurrence: widget.input.recurrence,
      notes: widget.input.notes,
    );
    return PaperSurface(
      child: Scaffold(
        appBar: AppBar(title: const Text('Review reminder')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Image.asset(
                'assets/paper/orb.webp',
                height: 110,
                excludeFromSemantics: true,
              ),
              FoldedPaperCard(
                surfaceColor: PaperSurface.lavender,
                padding: EdgeInsets.zero,
                child: Material(
                  color: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        TextField(
                          controller: title,
                          onChanged: (_) => setState(() => _reviewRevision++),
                          decoration: const InputDecoration(
                            labelText: 'Title',
                            suffixIcon: Icon(Icons.edit_outlined),
                          ),
                        ),
                        ListTile(
                          title: const Text('Date'),
                          subtitle: Text(
                            DateFormat('EEE, d MMM yyyy').format(when),
                          ),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: editDate,
                        ),
                        ListTile(
                          title: const Text('Time'),
                          subtitle: Text(DateFormat('h:mm a').format(when)),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: editTime,
                        ),
                        if (widget.input.recurrence != null)
                          Text('Repeat · ${widget.input.recurrence}'),
                        if (widget.input.notes != null)
                          Text(widget.input.notes!),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.voiceApprovalBuilder != null &&
                  title.text.trim().isNotEmpty)
                KeyedSubtree(
                  key: ValueKey(revision),
                  child: widget.voiceApprovalBuilder!(
                    context,
                    reviewedInput,
                    () =>
                        mounted &&
                        revision == _reviewRevision &&
                        (ModalRoute.of(context)?.isCurrent ?? true),
                  ),
                ),
              const SizedBox(height: 36),
              FilledButton.icon(
                icon: const Icon(Icons.check),
                label: const Text('Confirm reminder'),
                onPressed: title.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(
                        context,
                        CreateReminderInput(
                          title: title.text.trim(),
                          scheduledAt: when.toUtc(),
                          timezone: widget.input.timezone,
                          recurrence: widget.input.recurrence,
                          notes: widget.input.notes,
                        ),
                      ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
