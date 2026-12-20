import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../models/companion_config.dart';
import '../../models/wake_word.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/voice/voice_preference_store.dart';
import '../../services/voice/wake_word_service.dart';
import '../../widgets/glass_card.dart';
import 'control_catalog.dart';

class MasterControlScreen extends StatefulWidget {
  const MasterControlScreen({super.key});

  @override
  State<MasterControlScreen> createState() => _MasterControlScreenState();
}

class _MasterControlScreenState extends State<MasterControlScreen> {
  final _search = TextEditingController();
  String? _savingSetting;
  String? _controlError;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  T? _optionalWatch<T>() {
    try {
      return context.watch<T>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  bool _ownerAvailable(NimmyController controller, OwnerLockService? lock) =>
      controller.sessionActive && (lock?.unlocked ?? true);

  bool _sameSession(
    NimmyController controller,
    OwnerLockService? lock,
    int generation,
  ) =>
      mounted &&
      identical(context.read<NimmyController>(), controller) &&
      controller.sessionGeneration == generation &&
      _ownerAvailable(controller, lock);

  Future<void> _saveCompanion({
    required String setting,
    required NimmyCompanionConfig next,
    required NimmyController controller,
    required CompanionSettingsController companion,
    required OwnerLockService? lock,
  }) async {
    if (_savingSetting != null || !_ownerAvailable(controller, lock)) return;
    final generation = controller.sessionGeneration;
    setState(() {
      _savingSetting = setting;
      _controlError = null;
    });
    try {
      await companion.update(next);
      if (_sameSession(controller, lock, generation)) {
        setState(() => _controlError = companion.settingsError);
      }
    } catch (_) {
      if (_sameSession(controller, lock, generation)) {
        setState(() {
          _controlError = 'This setting could not be saved. Check its current value in Settings and try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _savingSetting = null);
    }
  }

  Future<void> _saveWake({
    required bool enabled,
    required NimmyController controller,
    required WakeWordService wake,
    required VoicePreferenceStore preferences,
    required OwnerLockService? lock,
  }) async {
    if (_savingSetting != null || !_ownerAvailable(controller, lock)) return;
    final generation = controller.sessionGeneration;
    setState(() {
      _savingSetting = 'wake';
      _controlError = null;
    });
    try {
      final result = await wake.setOptIn(enabled);
      if (!_sameSession(controller, lock, generation)) {
        await wake.disable();
        return;
      }
      // Save the service's accepted value, including an unsuccessful start that
      // leaves consent off. A saved preference alone never starts a microphone.
      await preferences.writeWakeOptIn(wake.optedIn);
      if (!_sameSession(controller, lock, generation)) {
        await wake.disable();
        return;
      }
      if (!result.success) {
        setState(() {
          _controlError = result.message ?? 'Wake detection could not confirm its microphone state. Check the voice controls.';
        });
      }
    } catch (_) {
      var released = false;
      try {
        final stopped = await wake.disable();
        released = stopped.success && stopped.audioReleased;
      } catch (_) {
        // Keep the failure visible; never infer that the microphone stopped.
      }
      if (_sameSession(controller, lock, generation)) {
        setState(() {
          _controlError = released
              ? 'Wake preference could not be saved. Detection is stopped for this session; check Settings before trying again.'
              : 'Wake preference could not be saved, and microphone release is unconfirmed. Check the voice controls.';
        });
      }
    } finally {
      if (mounted) setState(() => _savingSetting = null);
    }
  }

  String? _unavailableReason(ControlEntry entry, NimmyController controller) {
    final supported = switch (entry.capability) {
      ControlCapability.local => true,
      ControlCapability.automations => controller.supportsAutomations,
      ControlCapability.fullAiBackend =>
        controller.aiGatewayConfigured && !controller.chatOnlyGateway,
    };
    if (supported) return null;
    if (controller.chatOnlyGateway && controller.aiGatewayConfigured) {
      return 'Unavailable with the chat-only gateway. A full AI backend is required.';
    }
    return 'Configure a full AI backend to use this module.';
  }

  String _wakeDescription(
    WakeWordService? wake,
    VoicePreferenceStore? preferences,
  ) {
    if (wake == null) return 'Wake detection is unavailable on this device.';
    if (preferences == null) {
      return 'Wake preferences are unavailable. Check setup in Settings.';
    }
    if (wake.handsFree) return 'Hands-free is on. Background and lock screen included.';
    if (!wake.optedIn && wake.isEnabled) {
      return 'Opt-in is off; microphone release is unconfirmed. Check voice controls.';
    }
    if (!wake.canEnable) {
      return 'A usable Nimmy wake model is required. Use the microphone button.';
    }
    if (!wake.optedIn) {
      return 'Listen while open and unlocked. Enable hands-free on Home for the lock screen.';
    }
    if (wake.status == WakeWordStatus.active && !wake.suspended) {
      return 'Opted in. Listening while Nimmy is open and unlocked.';
    }
    if (!wake.explicitlyStarted && !wake.isEnabled) {
      return 'Opted in. Microphone off this session; start from Settings.';
    }
    return 'Opted in. Check the current microphone state in Settings.';
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final companion = context.watch<CompanionSettingsController>();
    final wake = _optionalWatch<WakeWordService>();
    final preferences = _optionalWatch<VoicePreferenceStore?>();
    final lock = _optionalWatch<OwnerLockService?>();
    final ownerAvailable = _ownerAvailable(controller, lock);
    final canChange = ownerAvailable && _savingSetting == null;
    final groups = searchControlCatalog(_search.text);
    final count = groups.fold<int>(
      0,
      (total, group) => total + group.entries.length,
    );
    final searching = _search.text.trim().isNotEmpty;
    final textScaler = MediaQuery.textScalerOf(context);

    return Scaffold(
      appBar: AppBar(
        leading: ModalRoute.of(context)?.canPop == true
            ? null
            : IconButton(
                tooltip: 'Home',
                onPressed: () => context.go('/home'),
                icon: const Icon(Icons.home_outlined),
              ),
        title: const Text(
          'Master Control',
          style: TextStyle(fontSize: 20, height: 1.15),
        ),
        toolbarHeight: math.max(kToolbarHeight, textScaler.scale(24) * 2 + 8),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(constraints.maxWidth, 1000.0);
            final contentWidth = math.max(0.0, width - NimmySpacing.md * 2);
            final columns = contentWidth >= 720 && textScaler.scale(16) <= 24
                ? 2
                : 1;
            final groupWidth = columns == 2
                ? (contentWidth - NimmySpacing.md) / 2
                : contentWidth;

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Center(
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      NimmySpacing.md,
                      NimmySpacing.xs,
                      NimmySpacing.md,
                      NimmySpacing.xl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Find your tools and manage everyday controls.',
                        ),
                        const SizedBox(height: NimmySpacing.md),
                        TextField(
                          key: const ValueKey('master-control-search'),
                          controller: _search,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => FocusScope.of(context).unfocus(),
                          decoration: InputDecoration(
                            labelText: 'Search',
                            hintText: 'Tasks, yaad, awaaz…',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: _clearSearch,
                                    icon: const Icon(Icons.close_rounded),
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: NimmySpacing.lg),
                        if (!searching) ...[
                          _connectionCard(controller, ownerAvailable),
                          const SizedBox(height: NimmySpacing.md),
                          GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _heading(context, 'Quick controls'),
                                if (_controlError != null) ...[
                                  const SizedBox(height: NimmySpacing.sm),
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _controlError!,
                                      key: const ValueKey('control-save-error'),
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error,
                                      ),
                                    ),
                                  ),
                                ],
                                _ControlSwitch(
                                  id: 'voice-replies',
                                  label: 'Voice replies',
                                  description: 'Read Nimmy’s replies aloud when supported.',
                                  value: companion.config.voiceTtsEnabled,
                                  saving: _savingSetting == 'voice-replies',
                                  onChanged: canChange
                                      ? (value) => _saveCompanion(
                                          setting: 'voice-replies',
                                          next: companion.config.copyWith(
                                            voiceTtsEnabled: value,
                                          ),
                                          controller: controller,
                                          companion: companion,
                                          lock: lock,
                                        )
                                      : null,
                                ),
                                const Divider(height: 1),
                                _ControlSwitch(
                                  id: 'floating-bubble',
                                  label: 'In-app floating bubble',
                                  description:
                                      'Show Nimmy’s bubble inside the app.',
                                  value: companion.config.floatingBubbleEnabled,
                                  saving: _savingSetting == 'floating-bubble',
                                  onChanged: canChange
                                      ? (value) => _saveCompanion(
                                          setting: 'floating-bubble',
                                          next: companion.config.copyWith(
                                            floatingBubbleEnabled: value,
                                          ),
                                          controller: controller,
                                          companion: companion,
                                          lock: lock,
                                        )
                                      : null,
                                ),
                                const Divider(height: 1),
                                _ControlSwitch(
                                  id: 'wake',
                                  label: 'Wake opt-in',
                                  description: _wakeDescription(
                                    wake,
                                    preferences,
                                  ),
                                  value: wake?.optedIn ?? false,
                                  saving: _savingSetting == 'wake',
                                  onChanged:
                                      canChange &&
                                          wake != null &&
                                          preferences != null &&
                                          (wake.optedIn ||
                                              (wake.canEnable &&
                                                  wake.activationAllowed))
                                      ? (value) => _saveWake(
                                          enabled: value,
                                          controller: controller,
                                          wake: wake,
                                          preferences: preferences,
                                          lock: lock,
                                        )
                                      : null,
                                ),
                                TextButton(
                                  onPressed: ownerAvailable
                                      ? () => context.push('/settings')
                                      : null,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  child: const Text('Open all settings'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: NimmySpacing.lg),
                        ],
                        Semantics(
                          liveRegion: searching,
                          child: Text(
                            '$count ${count == 1 ? 'module' : 'modules'}${searching ? ' found' : ''}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        const SizedBox(height: NimmySpacing.sm),
                        if (groups.isEmpty)
                          GlassCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _heading(context, 'No modules found'),
                                const SizedBox(height: NimmySpacing.xs),
                                const Text(
                                  'Try tasks, yaad, voice or settings.',
                                ),
                                TextButton(
                                  onPressed: _clearSearch,
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  child: const Text('Clear search'),
                                ),
                              ],
                            ),
                          )
                        else
                          Wrap(
                            spacing: NimmySpacing.md,
                            runSpacing: NimmySpacing.lg,
                            children: [
                              for (final group in groups)
                                SizedBox(
                                  width: groupWidth,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _heading(context, group.label),
                                      const SizedBox(height: NimmySpacing.xs),
                                      GlassCard(
                                        padding: EdgeInsets.zero,
                                        child: Column(
                                          children: [
                                            for (
                                              var i = 0;
                                              i < group.entries.length;
                                              i++
                                            ) ...[
                                              if (i != 0)
                                                const Divider(
                                                  height: 1,
                                                  indent: NimmySpacing.md,
                                                  endIndent: NimmySpacing.md,
                                                ),
                                              _ModuleTile(
                                                entry: group.entries[i],
                                                unavailableReason:
                                                    _unavailableReason(
                                                      group.entries[i],
                                                      controller,
                                                    ),
                                                ownerAvailable: ownerAvailable,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  Widget _connectionCard(NimmyController controller, bool ownerAvailable) {
    final configured = controller.aiGatewayConfigured;
    final title = !configured
        ? 'AI gateway not configured'
        : controller.chatOnlyGateway
        ? 'Chat gateway configured'
        : 'Full AI backend configured';
    final result = controller.isExecuting
        ? 'An action is running. Wait for it to finish.'
        : controller.isBusy
        ? 'Current request is in progress.'
        : controller.aiBrainReachable
        ? 'Last gateway request succeeded.'
        : 'No successful gateway result is currently confirmed.';

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(context, title),
          const SizedBox(height: NimmySpacing.xs),
          Text(
            !configured
                ? 'Local planning tools remain available. Manage AI connections in Settings.'
                : 'Configuration does not confirm a live connection.',
          ),
          const SizedBox(height: NimmySpacing.xs),
          Text(result, key: const ValueKey('control-ai-result')),
          const SizedBox(height: NimmySpacing.md),
          OutlinedButton(
            key: const ValueKey('control-stop-request'),
            onPressed:
                ownerAvailable && controller.isBusy && !controller.isExecuting
                ? () {
                    if (!_ownerAvailable(controller, _optionalReadLock()) ||
                        !controller.isBusy ||
                        controller.isExecuting) {
                      return;
                    }
                    controller.cancelActiveInteraction(
                      expectedGeneration: controller.interactionGeneration,
                    );
                  }
                : null,
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: NimmySpacing.xs),
              child: Row(
                children: [
                  Icon(Icons.stop_circle_outlined),
                  SizedBox(width: NimmySpacing.xs),
                  Expanded(child: Text('Stop current AI request')),
                ],
              ),
            ),
          ),
          const SizedBox(height: NimmySpacing.xs),
          Text(
            'Stops this request only. Microphone, voice playback and recording have separate controls.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  OwnerLockService? _optionalReadLock() {
    try {
      return context.read<OwnerLockService?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  Widget _heading(BuildContext context, String text) => Semantics(
    header: true,
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

class _ControlSwitch extends StatelessWidget {
  const _ControlSwitch({
    required this.id,
    required this.label,
    required this.description,
    required this.value,
    required this.saving,
    required this.onChanged,
  });

  final String id;
  final String label;
  final String description;
  final bool value;
  final bool saving;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: NimmySpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: NimmySpacing.xxs),
                Text(description),
                if (saving) ...[
                  const SizedBox(height: NimmySpacing.xxs),
                  const Text('Saving…'),
                ],
              ],
            ),
          ),
          const SizedBox(width: NimmySpacing.xs),
          Switch(
            key: ValueKey('control-$id'),
            value: value,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.padded,
          ),
        ],
      ),
    ),
  );
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.entry,
    required this.unavailableReason,
    required this.ownerAvailable,
  });

  final ControlEntry entry;
  final String? unavailableReason;
  final bool ownerAvailable;

  @override
  Widget build(BuildContext context) {
    final enabled = unavailableReason == null && ownerAvailable;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('control-module-${entry.id}'),
          onTap: enabled ? () => context.push(entry.route) : null,
          borderRadius: BorderRadius.circular(NimmyRadius.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(NimmySpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(entry.icon, color: NimmyColors.purple, size: 24),
                  const SizedBox(width: NimmySpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.label,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: NimmySpacing.xxs),
                        Text(entry.description),
                        if (unavailableReason != null) ...[
                          const SizedBox(height: NimmySpacing.xs),
                          Text(
                            unavailableReason!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: NimmySpacing.xs),
                  Icon(
                    enabled
                        ? Icons.chevron_right_rounded
                        : Icons.lock_outline_rounded,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
