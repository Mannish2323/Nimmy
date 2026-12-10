import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../models/nimmy_state.dart';
import '../../services/auth/auth_service.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/wake_word_service.dart';

enum UtilityTool { recordings, automations, messages, launcher, analytics }

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, required this.tool});
  final UtilityTool tool;
  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> with WidgetsBindingObserver {
  static const native = MethodChannel('ai.nimmy.nimmy/personal_tools');
  final draft = TextEditingController();
  bool busy = false, recording = false;
  String? error, result;
  List<String> clips = [];
  List<Map<String, dynamic>> rules = [];
  WakeWordService? _wake;
  NimmyController? _controller;
  final _audioOwner = Object();
  final _elapsed = Stopwatch();
  Timer? _clock;
  Future<void>? _pendingStart;
  Future<bool>? _closing;
  int _generation = 0;
  bool _playing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller ??= context.read<NimmyController>();
    try {
      _wake ??= context.read<WakeWordService>();
    } catch (_) {
      /* unavailable */
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run(refresh);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        widget.tool == UtilityTool.recordings) {
      ++_generation;
      unawaited(_closeAudio(resumeWake: false).catchError((Object _) => false));
    }
    if (state == AppLifecycleState.resumed &&
        widget.tool == UtilityTool.recordings &&
        !busy) {
      run(refresh);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.tool == UtilityTool.recordings) {
      ++_generation;
      _clock?.cancel();
      unawaited(_closeAudio(resumeWake: false).catchError((Object _) => false));
    }
    draft.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        error = switch (widget.tool) {
          UtilityTool.automations =>
            'Could not reach AI Brain. Check your connection, then retry.',
          UtilityTool.recordings =>
            'Recording unavailable. Check microphone permission or try a longer clip.',
          _ => 'Android could not open the requested app.',
        };
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get owner => context.read<AuthService>().currentUser.id;
  Future<void> refresh() async {
    if (!mounted) return;
    if (widget.tool == UtilityTool.recordings) {
      clips =
          await native.invokeListMethod<String>('list', {'owner': owner}) ?? [];
    } else if (widget.tool == UtilityTool.automations) {
      rules =
          (await context.read<NimmyController>().automationRequest('') as List)
              .map((row) => Map<String, dynamic>.from(row as Map))
              .toList();
    }
  }

  Future<void> toggleRecording() async {
    if (recording) {
      final saved = await _closeAudio();
      if (saved != true) throw StateError('Clip too short');
      await refresh();
      return;
    }
    final permission = await context.read<PermissionService>().request(
      NimmyPermission.microphone,
    );
    if (!mounted) return;
    if (permission != NimmyPermissionStatus.allowed) {
      throw StateError('Microphone permission needed');
    }
    final generation = ++_generation;
    final acquired = await _wake?.acquireAudio(_audioOwner) ?? false;
    if (!acquired) throw StateError('Audio is already in use');
    if (!mounted || generation != _generation) {
      await _wake?.releaseAudio(_audioOwner, resumeWake: false);
      return;
    }
    final start = native.invokeMethod<void>('record', {'owner': owner});
    _pendingStart = start;
    try {
      await start;
    } catch (_) {
      _pendingStart = null;
      await _closeAudio();
      rethrow;
    }
    _pendingStart = null;
    if (!mounted || generation != _generation) {
      await _closeAudio(resumeWake: false);
      return;
    }
    recording = true;
    _elapsed
      ..reset()
      ..start();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _controller?.setOrbState(
      NimmyOrbState.recording,
      message: 'Recording audio on this device',
    );
  }

  Future<bool> _closeAudio({bool resumeWake = true}) {
    final active = _closing;
    if (active != null) return active;
    final close = () async {
      final start = _pendingStart;
      if (start != null) {
        try {
          await start;
        } catch (_) {
          /* confirm cleanup below */
        }
      }
      // false means capture was released but the clip was too short to save.
      // null or a channel failure cannot acknowledge release; retain the lease.
      final saved = await native.invokeMethod<bool>('closeAudio');
      if (saved == null) throw StateError('Audio release was not acknowledged');
      _clock?.cancel();
      _elapsed.stop();
      recording = false;
      _playing = false;
      await _wake?.releaseAudio(_audioOwner, resumeWake: mounted && resumeWake);
      if (mounted) {
        if (_controller?.orbState == NimmyOrbState.recording) {
          _controller?.setOrbState(
            NimmyOrbState.idle,
            message: saved
                ? 'Recording saved on this device.'
                : 'The clip was too short to save.',
          );
        }
        setState(() {});
      }
      return saved;
    }();
    _closing = close;
    return close.whenComplete(() {
      if (identical(_closing, close)) _closing = null;
    });
  }

  Future<void> _playClip(String name) async {
    final generation = ++_generation;
    final acquired = await _wake?.acquireAudio(_audioOwner) ?? false;
    if (!acquired) throw StateError('Audio is already in use');
    if (!mounted || generation != _generation) {
      await _wake?.releaseAudio(_audioOwner, resumeWake: false);
      return;
    }
    setState(() => _playing = true);
    try {
      // Native completion resolves when playback ends or is explicitly stopped.
      await native.invokeMethod<void>('play', {'owner': owner, 'name': name});
    } finally {
      await _closeAudio(resumeWake: mounted && generation == _generation);
    }
  }

  Future<void> deleteClip(String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this recording?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await native.invokeMethod<void>('delete', {'owner': owner, 'name': name});
    await refresh();
  }

  Future<void> changeRule(String path, Map<String, dynamic> data) async {
    final response = await context.read<NimmyController>().automationRequest(
      path,
      body: data,
    );
    if (!mounted) return;
    if (path == '/run-due') {
      result = '${response["executed_count"]} due rules ran.';
    }
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<NimmyController>();
    final title = switch (widget.tool) {
      UtilityTool.recordings => 'Recordings',
      UtilityTool.automations => 'Automations',
      UtilityTool.messages => 'Messages',
      UtilityTool.launcher => 'App launcher',
      UtilityTool.analytics => 'Analytics',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            ListTile(
              title: Text(error!),
              trailing: TextButton(
                onPressed: busy ? null : () => run(refresh),
                child: const Text('Refresh'),
              ),
            ),
          if (widget.tool == UtilityTool.recordings) ...[
            const Text(
              'Record a private audio note. Leaving this screen stops capture.',
            ),
            if (recording)
              Semantics(
                liveRegion: true,
                child: Text(
                  'Recording • ${(_elapsed.elapsed.inSeconds ~/ 60).toString().padLeft(2, '0')}:${(_elapsed.elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            FilledButton.icon(
              onPressed: busy ? null : () => run(toggleRecording),
              icon: Icon(recording ? Icons.stop : Icons.mic),
              label: Text(recording ? 'Stop and save' : 'Start recording'),
            ),
            if (_playing)
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await _closeAudio();
                  } catch (_) {
                    if (mounted) {
                      setState(
                        () => error = 'Audio could not be stopped. Try again.',
                      );
                    }
                  }
                },
                icon: const Icon(Icons.stop),
                label: const Text('Stop playback'),
              ),
            if (clips.isEmpty && !busy) const Text('No saved clips yet.'),
            for (final clip in clips)
              ListTile(
                leading: const Icon(Icons.play_arrow),
                title: Text(
                  DateTime.fromMillisecondsSinceEpoch(
                    int.parse(clip.split('.').first),
                  ).toLocal().toString().split('.').first,
                ),
                trailing: IconButton(
                  tooltip: 'Delete recording',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: busy || recording
                      ? null
                      : () => run(() => deleteClip(clip)),
                ),
                enabled: !busy && !recording,
                onTap: busy || recording
                    ? null
                    : () => run(() => _playClip(clip)),
              ),
          ],
          if (widget.tool == UtilityTool.messages) ...[
            TextField(
              controller: draft,
              minLines: 3,
              maxLines: 8,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Message draft'),
            ),
            FilledButton(
              onPressed: busy || draft.text.trim().isEmpty
                  ? null
                  : () => run(
                      () => native.invokeMethod<void>('sms', {
                        'text': draft.text.trim(),
                      }),
                    ),
              child: const Text('Review in SMS app'),
            ),
            const Text('Choose the recipient and send from your SMS app.'),
          ],
          if (widget.tool == UtilityTool.launcher)
            for (final app in ['Calendar', 'Clock', 'Settings'])
              ListTile(
                title: Text(app),
                trailing: const Icon(Icons.open_in_new),
                onTap: busy
                    ? null
                    : () => run(
                        () => native.invokeMethod<void>('launch', {'app': app}),
                      ),
              ),
          if (widget.tool == UtilityTool.analytics)
            for (final entry in {
              'Completed tasks': c.tasks.where((t) => t.isCompleted).length,
              'Open tasks': c.tasks
                  .where((t) => !t.isCompleted && t.status.name != 'cancelled')
                  .length,
              'Upcoming reminders': c.pendingReminderCount,
              'Saved memories': c.memories.length,
              'Active missions': c.projects
                  .where((p) => p.icon == 'mission' && !p.isArchived)
                  .length,
            }.entries)
              Card(
                child: ListTile(
                  title: Text(entry.key),
                  trailing: Text('${entry.value}'),
                ),
              ),
          if (widget.tool == UtilityTool.automations) ...[
            const Text(
              'Schedule a briefing every 24 hours. Run due rules here when AI Brain is online.',
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () => run(
                      () => changeRule('', {
                        'name': 'Daily briefing',
                        'trigger_type': 'interval',
                        'trigger_config': {'seconds': 86400},
                        'action_type': 'daily_briefing',
                        'action_config': <String, dynamic>{},
                      }),
                    ),
              child: const Text('Create daily briefing rule'),
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => run(() => changeRule('/run-due', {})),
              child: const Text('Run due rules'),
            ),
            if (result != null) Text(result!),
            for (final rule in rules)
              SwitchListTile(
                title: Text('${rule["name"]}'),
                subtitle: Text('${rule["status"]}'),
                value: rule['status'] == 'active',
                onChanged: busy
                    ? null
                    : (active) => run(
                        () => changeRule(
                          '/${Uri.encodeComponent(rule["id"] as String)}/${active ? "resume" : "pause"}',
                          {},
                        ),
                      ),
              ),
          ],
        ],
      ),
    );
  }
}
