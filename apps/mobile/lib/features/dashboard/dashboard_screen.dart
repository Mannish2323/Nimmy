import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../core/config/app_config.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/auth/auth_service.dart';
import '../../models/audit_event.dart';
import '../../models/wake_word.dart';
import '../../services/permissions/permission_service.dart';
import '../../services/voice/wake_word_service.dart';
import '../../services/voice/voice_preference_store.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';
import '../settings/ai_connection_entry.dart';
import '../voice/live_call.dart';
import '../voice/voice_screen.dart' show VoiceLaunchRequest;

const _bg = Color(0xFF131124);
const _panel = Color(0xFF24213D);
const _ink = Color(0xFFFFFAEF);
const _muted = Color(0xFFC3BDD7);
const _mint = Color(0xFFD5C2FF);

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
                      Text('PERSONAL WORKSPACE', style: TextStyle(color: _muted,
                        fontSize: 10, letterSpacing: 2.4)),
                    ],
                  )),
                  IconButton(tooltip: 'System check',
                    onPressed: () => _showChecks(context),
                    icon: const Icon(Icons.monitor_heart_outlined, color: _mint)),
                  IconButton(tooltip: 'Settings',
                    onPressed: () => context.push('/settings'),
                    icon: const Icon(Icons.tune_rounded, color: _mint)),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: const Text('Motion Studio'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('Nimmy · Preview')),
                        body: const SafeArea(child: AndroidView(
                          viewType: 'ai.nimmy.nimmy/motion',
                        )),
                      )),
                    ),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.graphic_eq),
                    label: const Text('Live · Aoede'),
                    onPressed: controller.isBusy ? null : () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const LiveCall())),
                  )),
                ]),
                const SizedBox(height: 10),
                const _AssistantConsole(),
                const SizedBox(height: 12),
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
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  ActionChip(avatar: const Icon(Icons.chat_bubble_outline, size: 17),
                    label: const Text('Type a message'), onPressed: () => context.push('/voice')),
                  ActionChip(avatar: const Icon(Icons.fact_check_outlined, size: 17),
                    label: const Text('System check'), onPressed: () => _showChecks(context)),
                ]),
                const SizedBox(height: 24),
                const Text('WORKFORCE', style: TextStyle(
                  color: _mint, fontSize: 11, letterSpacing: 2.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                const Text('Workspace', style: TextStyle(
                  color: _ink, fontSize: 19, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                _WorkspaceTile(key: const Key('home_master_control'),
                  icon: Icons.dashboard_customize_outlined, title: 'Master Control',
                  detail: 'Manage tools, permissions and capabilities', onTap: () => context.push('/control')),
                _WorkspaceTile(icon: Icons.check_circle_outline, title: 'Tasks',
                  detail: '$count open tasks', onTap: () => context.go('/tasks')),
                _WorkspaceTile(icon: Icons.flag_outlined, title: 'Missions',
                  detail: 'Plan a project and track its steps', onTap: () => context.push('/missions')),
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
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.only(topLeft: Radius.circular(30),
          topRight: Radius.circular(8), bottomLeft: Radius.circular(12), bottomRight: Radius.circular(30)),
        border: Border.all(color: const Color(0xFF534971)),
        gradient: const RadialGradient(center: Alignment(0, -.35), radius: .85,
          colors: [Color(0xFF483571), Color(0xFF252443), Color(0xFF17192F)])),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('VOICE ASSISTANT',
            textAlign: TextAlign.center,
            style: TextStyle(color: tint, letterSpacing: 2, fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Center(
            child: NimmyOrbWidget(
                size: 156,
                auroraBloom: true,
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


Future<void> _showChecks(BuildContext context) async {
  final controller = context.read<NimmyController>();
  final config = context.read<AppConfig?>();
  final auth = context.read<AuthService?>();
  final access = context.read<OwnerLockService?>();
  final permissions = context.read<PermissionService?>();
  final wake = context.read<WakeWordService?>();
  final owner = controller.sessionGeneration;
  var keyStatus = 'No active personal key';
  var microphone = 'Status unavailable';
  try {
    final profile = await controller.personalAi?.readSettings();
    if (profile != null) {
      keyStatus = '${profile.provider.label} · ${profile.model} saved';
    }
  } catch (_) {
    keyStatus = 'Cannot open encrypted storage';
  }
  try {
    final status = await permissions?.status(NimmyPermission.microphone);
    if (status != null) microphone = status.name;
  } catch (_) {
    microphone = 'Check Android permission settings';
  }
  if (!context.mounted || !controller.sessionActive ||
      controller.sessionGeneration != owner || access?.unlocked == false) {
    return;
  }
  final backend = config?.hasSecureAiEndpoint == true && config?.usesChatOnlyGateway == false;
  final voice = !backend ? 'Voice backend missing · use Gemini voice'
      : auth?.isAuthenticated != true ? 'Sign in to request a voice token'
      : 'Configured · tap to try a room';
  final checks = [
    (Icons.key_rounded, 'Chat provider', keyStatus, '/settings'),
    (Icons.mic_none_rounded, 'Microphone', microphone, '/permissions'),
    (Icons.record_voice_over_outlined, 'Nimmy voice', 'Phone mic · enable natural voice in Gemini settings', '/voice'),
    (Icons.graphic_eq_rounded, 'LiveKit', voice, '/voice?transport=livekit'),
    (Icons.hearing, 'Wake word', wake?.status.name ?? 'Unavailable', '/settings'),
    (Icons.lock_outline, 'App lock', access == null ? 'Unavailable' :
        access.appLockEnabled ? 'Enabled · phone verification required' : 'Off · phone must be unlocked', '/settings'),
  ];
  final route = await showModalBottomSheet<String>(
    context: context, isScrollControlled: true, useSafeArea: true,
    backgroundColor: _bg, showDragHandle: true,
    builder: (sheet) => SafeArea(child: ListView(
      shrinkWrap: true, padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      children: [
        const Text('System check', style: TextStyle(color: _ink, fontSize: 24, fontWeight: FontWeight.w700)),
        const Padding(padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Local status only. Tap a row to test or change it.', style: TextStyle(color: _muted))),
        for (final row in checks)
          _WorkspaceTile(icon: row.$1, title: row.$2, detail: row.$3,
            onTap: () => Navigator.pop(sheet, row.$4)),
      ],
    )),
  );
  if (context.mounted && route != null && controller.sessionActive &&
      owner == controller.sessionGeneration) {
    await context.push(route);
  }
}
