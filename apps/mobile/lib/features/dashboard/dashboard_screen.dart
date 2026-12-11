import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../models/audit_event.dart';
import '../../models/wake_word.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../services/voice/voice_preference_store.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';
import '../settings/ai_connection_entry.dart';
import '../voice/voice_screen.dart' show VoiceLaunchRequest;

const _bg = Color(0xFF08151B);
const _panel = Color(0xFF10252D);
const _ink = Color(0xFFE9F8F6);
const _muted = Color(0xFFA7BEC5);
const _mint = Color(0xFF87E9DF);

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final next = controller.nextReminder;
    final count = controller.tasks.where((task) => !task.isCompleted).length;
    final scheme = ColorScheme.fromSeed(seedColor: _mint,
      brightness: Brightness.dark, surface: _bg);
    return Theme(
      data: ThemeData(useMaterial3: true, colorScheme: scheme,
        scaffoldBackgroundColor: _bg),
      child: ColoredBox(
        color: _bg,
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 112),
              children: [
                Row(children: [
                  const Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('nimmy ✦', style: TextStyle(color: _ink,
                        fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -.7)),
                      SizedBox(height: 3),
                      Text('PERSONAL OS', style: TextStyle(color: _muted,
                        fontSize: 10, letterSpacing: 2.4)),
                    ],
                  )),
                  IconButton(tooltip: 'Settings',
                    onPressed: () => context.push('/settings'),
                    icon: const Icon(Icons.tune_rounded, color: _mint)),
                ]),
                const SizedBox(height: 12),
                const _AssistantConsole(),
                FilledButton.icon(
                  key: const Key('shell_orb_button'),
                  onPressed: () => context.push('/voice', extra: VoiceLaunchRequest()),
                  style: FilledButton.styleFrom(backgroundColor: _mint,
                    foregroundColor: _bg, minimumSize: const Size.fromHeight(52)),
                  icon: const Icon(Icons.mic_none_rounded),
                  label: const Text('Talk to Nimmy'),
                ),
                const SizedBox(height: 10),
                const AiConnectionEntry(),
                const SizedBox(height: 24),
                const Text('Workspace', style: TextStyle(
                  color: _ink, fontSize: 19, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                _WorkspaceTile(key: const Key('home_master_control'),
                  icon: Icons.dashboard_customize_outlined, title: 'Master Control',
                  detail: 'Tools and capabilities', onTap: () => context.push('/control')),
                _WorkspaceTile(icon: Icons.check_circle_outline, title: 'Tasks',
                  detail: '$count open tasks', onTap: () => context.go('/tasks')),
                _WorkspaceTile(icon: Icons.flag_outlined, title: 'Missions',
                  detail: 'Projects and steps', onTap: () => context.push('/missions')),
                _WorkspaceTile(icon: Icons.alarm_rounded, title: next?.title ?? 'Nothing scheduled',
                  detail: next == null ? 'Next reminder' :
                    DateFormat('EEE, d MMM · h:mm a').format(next.scheduledAt.toLocal()),
                  onTap: () => context.push('/reminders')),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  OutlinedButton.icon(onPressed: () => context.push('/voice?compose=reminder'),
                    icon: const Icon(Icons.add_alarm), label: const Text('Add reminder')),
                  OutlinedButton.icon(onPressed: () => context.push('/voice?compose=memory'),
                    icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save memory')),
                  OutlinedButton.icon(onPressed: () => context.push('/notes'),
                    icon: const Icon(Icons.edit_note), label: const Text('Notes')),
                ]),
                const SizedBox(height: 20),
                Row(children: [
                  const Expanded(child: Text('Recent activity', style: TextStyle(
                    color: _ink, fontSize: 19, fontWeight: FontWeight.w600))),
                  TextButton(onPressed: () => context.push('/audit'), child: const Text('View all')),
                ]),
                if (controller.auditEvents.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text('Confirmed actions will appear here.', style: TextStyle(color: _muted)))
                else
                  for (final event in controller.auditEvents.take(3))
                    _WorkspaceTile(
                      icon: event.status == AuditStatus.executed
                          ? Icons.check_circle_outline : Icons.history_rounded,
                      title: event.toolName.replaceAll('_', ' '),
                      detail: DateFormat('d MMM · h:mm a').format(event.createdAt.toLocal()),
                      onTap: () => context.push('/audit')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({super.key, required this.icon, required this.title,
    required this.detail, required this.onTap});
  final IconData icon;
  final String title, detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Material(
      color: _panel,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(children: [
            Icon(icon, color: _mint, size: 22),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 12)),
              ])),
            const Icon(Icons.chevron_right_rounded, color: _muted),
          ]),
        ),
      ),
    ),
  );
}

class _AssistantConsole extends StatefulWidget {
  const _AssistantConsole();

  @override
  State<_AssistantConsole> createState() => _AssistantConsoleState();
}

class _AssistantConsoleState extends State<_AssistantConsole> {
  bool _changing = false;
  String? _error;

  Future<void> _changeWake(bool enabled) async {
    final wake = context.read<WakeWordService?>();
    final store = context.read<VoicePreferenceStore?>();
    final controller = context.read<NimmyController>();
    final permissions = context.read<PermissionService>();
    if (_changing || wake == null || store == null) return;
    final owner = controller.sessionGeneration;
    bool current() => mounted && controller.sessionActive && controller.sessionGeneration == owner;
    setState(() {
      _changing = true;
      _error = null;
    });
    try {
      if (!enabled) {
        final stopped = await wake.disable();
        await store.writeWakeOptIn(false);
        if (!stopped.success && mounted) {
          setState(() => _error = stopped.message ?? 'Microphone stop is not confirmed.');
        }
        return;
      }
      // Only a direct Enable action can request Android permissions. Never
      // prompt or begin recording merely because the app is opened.
      for (final permission in [NimmyPermission.microphone, NimmyPermission.notifications]) {
        if (!current()) return;
        final existing = await permissions.status(permission);
        if (!current()) return;
        if (existing != NimmyPermissionStatus.allowed &&
            await permissions.request(permission) != NimmyPermissionStatus.allowed) {
          if (mounted) setState(() => _error = 'Allow microphone and notifications to enable wake detection.');
          return;
        }
        if (!current()) return;
      }
      if (!current()) return;
      await wake.refreshCapabilities();
      if (!current() || !wake.canEnable) {
        if (mounted) setState(() => _error = 'Wake model unavailable. Tap Talk to Nimmy instead.');
        return;
      }
      // The explicit opt-in survives an Android permission Activity temporarily
      // pausing the workspace. The existing scope gate owns microphone startup.
      await store.writeWakeOptIn(true);
      if (!current()) return;
      wake.restoreOptIn(true, autoStartOnForeground: true);
      if (wake.activationAllowed) {
        final result = await wake.enable();
        if (!result.success && mounted) {
          setState(() => _error = result.message ?? 'Wake could not start. Retry or use the microphone.');
        }
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Wake setup did not complete. Check Android permissions and retry.');
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final wake = context.watch<WakeWordService?>();
    final store = context.watch<VoicePreferenceStore?>();
    final listening = wake?.status == WakeWordStatus.active && wake?.activationAllowed == true;
    final status = listening
        ? 'Wake detection active'
        : wake?.status == WakeWordStatus.starting
        ? 'Starting wake detection'
        : wake?.optedIn == true
        ? 'Wake paused or unavailable'
        : 'Wake detection off';
    final ready = wake?.canEnable == true && store != null;
    final tint = listening ? const Color(0xFF64E8CF) : const Color(0xFF9AB2C5);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      decoration: const BoxDecoration(color: Color(0xFF08151B)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('PERSONAL ASSISTANT',
            textAlign: TextAlign.center,
            style: TextStyle(color: tint, letterSpacing: 2, fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Center(
            child: NimmyOrbWidget(
                size: 184,
                holographic: true,
                state: listening && controller.orbState == NimmyOrbState.idle
                    ? NimmyOrbState.wakeDetected : controller.orbState,
                onTap: () => context.push('/voice', extra: VoiceLaunchRequest()),
            ),
          ),
          Semantics(
            liveRegion: true,
            child: Text(status,
              key: const Key('home_wake_status'),
              textAlign: TextAlign.center,
              style: TextStyle(color: tint, fontWeight: FontWeight.w700, fontSize: 16)),
          ),
          const SizedBox(height: 7),
          Text(listening
              ? 'Say “Hey Nimmy”, then speak your command.'
              : 'Enable hands-free once. Listening stays inside your unlocked app.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFD3E3EA), height: 1.4)),
          const SizedBox(height: 12),
          if (wake != null && store != null)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!listening)
                  FilledButton.tonalIcon(
                    key: const Key('home_enable_wake'),
                    onPressed: _changing || !ready ? null : () => _changeWake(true),
                    icon: const Icon(Icons.hearing),
                    label: Text(wake.optedIn ? 'Retry wake' : 'Enable hands-free'),
                  ),
                if (wake.optedIn)
                  OutlinedButton(
                    key: const Key('home_disable_wake'),
                    onPressed: _changing ? null : () => _changeWake(false),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFD3E3EA)),
                    child: const Text('Turn off'),
                  ),
              ],
            ),
          if (_error != null || wake?.errorCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error ?? wake?.message ?? 'Wake setup needs attention.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFFC2B6))),
            ),
          if (!ready)
            TextButton(
              onPressed: () => context.push('/permissions'),
              child: const Text('Review permissions', style: TextStyle(color: Color(0xFF9FD8EB))),
            ),
        ],
      ),
    );
  }
}

