import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../models/project.dart';
import '../../models/task.dart';

class MissionsScreen extends StatefulWidget {
  const MissionsScreen({super.key, this.draft});
  final String? draft;
  @override
  State<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends State<MissionsScreen> {
  bool busy = false;
  @override
  void initState() {
    super.initState();
    if (widget.draft != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) editName(initial: widget.draft!);
      });
    }
  }

  Future<void> save(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save your change. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editName({
    String initial = '',
    NimmyProject? mission,
    NimmyTask? step,
  }) async {
    var text = step?.title ?? initial;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          mission == null
              ? 'Create mission'
              : step == null
              ? 'Add step'
              : 'Edit step',
        ),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          maxLength: 180,
          onChanged: (v) => text = v,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (text.trim().isNotEmpty) Navigator.pop(ctx, text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || value == null) return;
    final c = context.read<NimmyController>();
    await save(
      () => mission == null
          ? c.createProject(title: value, icon: 'mission')
          : step == null
          ? c.createTask(title: value, projectId: mission.id)
          : c.updateTask(step.copyWith(title: value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<NimmyController>();
    final missions = c.projects.where(
      (p) => p.icon == 'mission' && !p.isArchived,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Missions')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: busy ? null : () => editName(),
            icon: const Icon(Icons.add),
            label: const Text('Create mission'),
          ),
          if (missions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Give your mission a name, then add one step you can finish today.',
              ),
            ),
          for (final m in missions)
            Builder(
              builder: (context) {
                final steps = c.tasks
                    .where((t) => t.projectId == m.id)
                    .toList();
                final done = steps.where((t) => t.isCompleted).length;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text('$done of ${steps.length} steps complete'),
                        LinearProgressIndicator(
                          value: steps.isEmpty ? 0 : done / steps.length,
                        ),
                        for (final t in steps)
                          Row(
                            children: [
                              Expanded(
                                child: CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  value: t.isCompleted,
                                  title: Text(t.title),
                                  onChanged: busy
                                      ? null
                                      : (_) => save(
                                          () => c.toggleTaskCompletion(t),
                                        ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit step',
                                onPressed: busy
                                    ? null
                                    : () => editName(mission: m, step: t),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            ],
                          ),
                        TextButton.icon(
                          onPressed: busy ? null : () => editName(mission: m),
                          icon: const Icon(Icons.add),
                          label: const Text('Add step'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
