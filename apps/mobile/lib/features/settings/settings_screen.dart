import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../models/companion_config.dart';
import '../../services/auth/auth_service.dart';
import '../../services/auth/owner_lock_service.dart';
import '../../services/voice/voice_preference_store.dart';
import '../../services/voice/wake_word_service.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/nimmy_dialog.dart';
import '../../widgets/nimmy_snackbar.dart';
import '../../widgets/status_badge.dart';
import '../../services/ai/personal_ai_connection.dart';
import 'personal_ai_dialog.dart';

/// Complete 10-section Settings screen backed by persisted Hive companion config,
/// live permission/overlay bridges, and cloud account controls.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  CompanionSettingsController? _maybeCompanion(BuildContext context) {
    try {
      return context.watch<CompanionSettingsController>();
    } catch (_) {
      return null;
    }
  }

  T? _optional<T>(BuildContext context) {
    try {
      return context.watch<T>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final authService = context.watch<AuthService>();
    final companion = _maybeCompanion(context);
    final cfg = companion?.config ?? const NimmyCompanionConfig();
    final wake = _optional<WakeWordService>(context);
    final voicePreferences = _optional<VoicePreferenceStore?>(context);
    final ownerLock = _optional<OwnerLockService?>(context);
    final isAuthenticated = authService.isAuthenticated;
    final user = authService.currentUser;

    Future<void> save(NimmyCompanionConfig next) async {
      await companion?.update(next);
      if (context.mounted && companion?.settingsError != null) {
        NimmySnackbar.showError(context, companion!.settingsError!);
      }
    }

    Future<void> editAssistantName() async {
      if (companion == null) return;
      final formKey = GlobalKey<FormState>();
      var name = companion.config.assistantName;
      final chosen = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Assistant name'),
          content: Form(
            key: formKey,
            child: TextFormField(
              key: const Key('assistant-name-field'),
              initialValue: name,
              autofocus: true,
              maxLength: 24,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Choose a name',
                helperText: 'Display and personal AI chat. Wake phrase remains Hey Nimmy.',
              ),
              onChanged: (value) => name = value,
              validator: (value) => NimmyCompanionConfig.isValidAssistantName(value ?? '')
                  ? null
                  : 'Enter 1–24 letters or numbers, spaces, apostrophes or hyphens.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, NimmyCompanionConfig.defaultAssistantName),
              child: const Text('Reset'),
            ),
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true) {
                  Navigator.pop(dialogContext, name.trim());
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (chosen != null && context.mounted) {
        await save(companion.config.copyWith(assistantName: chosen));
      }
    }

    Future<void> closeCloudSession() async {
      try {
        await authService.signOut();
        if (context.mounted) {
          NimmySnackbar.showSuccess(context, 'Signed out on this device.');
        }
      } catch (_) {
        if (context.mounted) {
          NimmySnackbar.showError(
            context,
            authService.sessionWarning ?? 'The session is closed, but saved sign-in data could not be fully cleared.',
          );
        }
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          NimmySpacing.lg,
          NimmySpacing.sm,
          NimmySpacing.lg,
          NimmySpacing.xl,
        ),
        children: [
          GlassCard(
            borderColor: isAuthenticated
                ? NimmyColors.green.withValues(alpha: 0.35)
                : NimmyColors.purple.withValues(alpha: 0.35),
            onTap: isAuthenticated ? null : () => context.push('/auth'),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: NimmyColors.primaryGradient,
                  ),
                  child: Center(
                    child: Text(
                      isAuthenticated
                          ? (user.displayName?.isNotEmpty == true
                                ? user.displayName![0].toUpperCase()
                                : user.email[0].toUpperCase())
                          : 'N',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: NimmySpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAuthenticated
                            ? (user.displayName ?? 'Nimmy User')
                            : 'Local profile',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isAuthenticated
                            ? user.email
                            : 'Sign in to connected services. Sync is paused.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  label: isAuthenticated ? 'SIGNED IN' : 'LOCAL',
                  color: isAuthenticated
                      ? NimmyColors.green
                      : NimmyColors.amber,
                ),
              ],
            ),
          ),
          const SizedBox(height: NimmySpacing.xl),

          if (authService.sessionWarning != null)
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(
                authService.sessionWarning!,
                key: const Key('auth-session-warning'),
              ),
              subtitle: TextButton(
                onPressed: authService.isOperationPending
                    ? null
                    : closeCloudSession,
                child: const Text('Clear saved sign-in data'),
              ),
            ),

          if (isAuthenticated)
            _Section(
              title: 'Account',
              children: [
                _SettingsTile(
                  icon: Icons.logout_rounded,
                  title: 'Sign Out',
                  subtitle: 'Close this owner session; open the separate local profile',
                  onTap: () async {
                    final confirm = await NimmyDialog.showConfirmation(
                      context,
                      title: 'Sign Out',
                      message: 'Your account vault stays on this device. Signing out closes its session and opens the separate local profile.',
                      confirmLabel: 'Sign Out',
                      isDestructive: false,
                    );
                    if (confirm == true && context.mounted) {
                      await closeCloudSession();
                    }
                  },
                ),
                const ListTile(
                  enabled: false,
                  leading: Icon(Icons.delete_forever_rounded),
                  title: Text('Delete Account'),
                  subtitle: Text(
                    'Account deletion is not available in this version.',
                  ),
                ),
              ],
            ),

          // 1. Appearance
          _Section(
            title: '1. Appearance',
            children: [
              _SettingsTile(
                icon: Icons.code_rounded,
                title: 'Developer Studio',
                subtitle: 'Frontend customization and backend controls',
                onTap: () => context.push('/developer-studio'),
              ),
              ListTile(
                key: const Key('assistant-name-setting'),
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Assistant name'),
                subtitle: Text(cfg.assistantName),
                trailing: const Icon(Icons.chevron_right),
                enabled: companion != null,
                onTap: companion == null ? null : editAssistantName,
              ),
              _SettingsTile(
                icon: Icons.palette_outlined,
                title: 'Open Bubble Studio',
                subtitle: cfg.orbStyle == NimmyOrbStyle.purpleModel
                    ? 'Purple AI • ${cfg.bubbleSize.round()} px'
                    : '${cfg.theme.label} • ${cfg.hat.name} • ${cfg.bubbleSize.round()} px',
                badge: 'STUDIO',
                onTap: () => context.push('/bubble-studio'),
              ),
              if (cfg.orbStyle == NimmyOrbStyle.companion)
                _SettingsTile(
                  icon: Icons.face_retouching_natural_rounded,
                  title: 'Eye Style & Mood',
                  subtitle: '${cfg.eyeStyle.name} eyes • ${cfg.mood.name} mood',
                  onTap: () => context.push('/bubble-studio'),
                ),
            ],
          ),

          // 2. Animation
          _Section(
            title: '2. Animation',
            children: [
              if (cfg.orbStyle == NimmyOrbStyle.companion)
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_outlined),
                  title: const Text('Realistic Blinking Eyes'),
                  subtitle: const Text(
                    'Natural periodic blinks on Hydro Slime',
                  ),
                  value: cfg.blinkEnabled,
                  onChanged: (v) => save(cfg.copyWith(blinkEnabled: v)),
                ),
              const ListTile(
                leading: Icon(Icons.motion_photos_on_outlined),
                title: Text('Companion motion'),
                subtitle: Text('Manage idle movement in Battery & Performance.'),
              ),
              if (cfg.orbStyle == NimmyOrbStyle.companion)
                SwitchListTile(
                  secondary: const Icon(Icons.bedtime_outlined),
                  title: const Text('Sleep Mode (Zzz)'),
                  subtitle: const Text('Cozy resting expression when idle'),
                  value: cfg.sleepModeEnabled,
                  onChanged: (v) => save(cfg.copyWith(sleepModeEnabled: v)),
                ),
            ],
          ),

          // 3. Behavior & Floating Bubble
          _Section(
            title: '3. Behavior',
            children: [
              if (cfg.orbStyle != NimmyOrbStyle.purpleModel)
                SwitchListTile(
                  secondary: const Icon(Icons.touch_app_outlined),
                  title: const Text('Follow Finger Touch'),
                  subtitle: const Text(
                    'Deform droplets as you move your finger',
                  ),
                  value: cfg.followTouch,
                  onChanged: (v) => save(cfg.copyWith(followTouch: v)),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.dock_rounded),
                title: const Text('Auto Edge-Snap'),
                subtitle: const Text(
                  'Snap floating bubble smoothly to screen edge',
                ),
                value: cfg.autoEdgeSnap,
                onChanged: (v) => save(cfg.copyWith(autoEdgeSnap: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.bubble_chart_outlined),
                title: const Text('In-App Floating Bubble'),
                subtitle: const Text('Show draggable Nimmy Bubble inside app'),
                value: cfg.floatingBubbleEnabled,
                onChanged: (v) => save(cfg.copyWith(floatingBubbleEnabled: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.layers_outlined),
                title: const Text('Android System Overlay (Over Other Apps)'),
                subtitle: Text(
                  companion?.overlayError ??
                      (companion?.systemOverlayRunning == true
                          ? 'Active over other apps • tap bubble to return'
                          : companion?.overlayPermissionGranted == true
                          ? 'Permission granted • ready to launch'
                          : 'Requires Display over other apps permission'),
                ),
                value: cfg.systemOverlayEnabled,
                onChanged: companion == null
                    ? null
                    : (v) async {
                        await companion.toggleSystemOverlay(v);
                      },
              ),
            ],
          ),

          // 4. Sound & Vibration
          _Section(
            title: '4. Sound & Haptics',
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.volume_up_outlined),
                title: const Text('Spoken Voice Responses (TTS)'),
                subtitle: const Text('Speak Nimmy replies aloud'),
                value: cfg.voiceTtsEnabled,
                onChanged: (v) => save(cfg.copyWith(voiceTtsEnabled: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.vibration_rounded),
                title: const Text('Touch & Drop Haptics'),
                subtitle: const Text('Tactile vibration when dragging to bin'),
                value: cfg.vibrationHaptics,
                onChanged: (v) => save(cfg.copyWith(vibrationHaptics: v)),
              ),
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: Text(
                  'Voice Volume (${(cfg.voiceVolume * 100).round()}%)',
                ),
                subtitle: Slider(
                  value: cfg.voiceVolume,
                  onChanged: (v) => save(cfg.copyWith(voiceVolume: v)),
                ),
              ),
            ],
          ),

          // 5. AI & Voice Controls
          _Section(
            title: '5. AI & Controlled Tools',
            children: [
              if (controller.personalAi != null)
                _SettingsTile(
                  icon: Icons.key_rounded,
                  title: 'AI connections & learning',
                  subtitle: 'Add, test and switch personal API keys',
                  onTap: () async {
                    final connection = controller.personalAi!;
                    final generation = controller.interactionGeneration;
                    bool current() =>
                        controller.sessionActive &&
                        controller.interactionGeneration == generation &&
                        !controller.isBusy &&
                        !controller.isExecuting;
                    if (!current()) return;
                    PersonalAiSettings? initial;
                    try {
                      initial = await connection.readSettings();
                    } on PersonalAiException catch (e) {
                      if (context.mounted) {
                        NimmySnackbar.showError(context, e.message);
                      }
                    }
                    if (!context.mounted || !current()) return;
                    final saved = await showDialog<bool>(
                      context: context,
                      builder: (_) => PersonalAiDialog(
                        connection: connection,
                        initial: initial,
                        sessionCurrent: current,
                      ),
                    );
                    if (saved == true && context.mounted && current()) {
                      NimmySnackbar.showSuccess(
                        context,
                        'Connection verified. Nimmy will use this key for chat.',
                      );
                    }
                  },
                ),
              _SettingsTile(
                icon: Icons.record_voice_over_outlined,
                title: 'Voice Transport & Wake Detection',
                subtitle: 'Your phone’s speech service may use the internet.',
                onTap: () => context.push('/voice'),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.hearing_outlined),
                title: const Text('Say “Nimmy”'),
                subtitle: Text(
                  wake?.capabilities.modelStatus == 'invalid'
                      ? 'Model validation failed. Use the microphone button.'
                      : wake?.canEnable == true
                      ? 'Automatically starts while Nimmy is open on your unlocked phone. Tap off to stop.'
                      : 'A usable Nimmy wake model is not installed. Use the microphone button.',
                ),
                value: wake?.optedIn ?? false,
                onChanged: wake == null || (!wake.canEnable && !wake.optedIn)
                    ? null
                    : (enabled) async {
                        final outcome = await wake.setOptIn(enabled);
                        try {
                          if (voicePreferences == null) {
                            throw StateError('Preference store unavailable');
                          }
                          await voicePreferences.writeWakeOptIn(wake.optedIn);
                        } catch (_) {
                          await wake.setOptIn(false);
                          if (context.mounted) {
                            NimmySnackbar.showError(
                              context,
                              'Wake preference could not be saved. Wake detection stays off.',
                            );
                          }
                          return;
                        }
                        if (!outcome.success && context.mounted) {
                          NimmySnackbar.showError(
                            context,
                            outcome.message ??
                                'Wake detection could not be changed.',
                          );
                        }
                      },
              ),
              if (wake?.optedIn == true && !wake!.explicitlyStarted)
                ListTile(
                  title: const Text('Microphone off'),
                  subtitle: const Text('Retry starting the saved wake preference.'),
                  trailing: TextButton(
                    onPressed: !wake.canEnable || !wake.activationAllowed
                        ? null
                        : () async {
                            final result = await wake.enable();
                            if (!result.success && context.mounted) {
                              NimmySnackbar.showError(
                                context,
                                result.message ??
                                    'Wake detection could not start.',
                              );
                            }
                          },
                    child: const Text('Start'),
                  ),
                ),
              ListTile(
                enabled: false,
                leading: const Icon(Icons.psychology_outlined),
                title: const Text('AI Response Style'),
                subtitle: const Text(
                  'Provider response-style control is not connected yet.',
                ),
                trailing: DropdownButton<AiResponseStyle>(
                  value: cfg.responseStyle,
                  underline: const SizedBox.shrink(),
                  onChanged: null,
                  items: AiResponseStyle.values
                      .map(
                        (s) => DropdownMenuItem(value: s, child: Text(s.name)),
                      )
                      .toList(),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.verified_user_outlined),
                title: const Text('Confirm Before Tool Mutations'),
                subtitle: const Text(
                  'Voice and AI proposals always require a current review.',
                ),
                value: true,
                onChanged: null,
              ),
            ],
          ),

          // 6. Language
          _Section(
            title: '6. Language',
            children: [
              ListTile(
                leading: const Icon(Icons.translate_rounded),
                title: const Text('Companion Language'),
                subtitle: const Text(
                  'Language hint for speech recognition and device voice. Installed voices determine support.',
                ),
                trailing: DropdownButton<NimmyLanguage>(
                  value: cfg.language,
                  underline: const SizedBox.shrink(),
                  onChanged: (val) {
                    if (val != null) save(cfg.copyWith(language: val));
                  },
                  items: const [
                    DropdownMenuItem(
                      value: NimmyLanguage.english,
                      child: Text('English'),
                    ),
                    DropdownMenuItem(
                      value: NimmyLanguage.hindi,
                      child: Text('Hindi'),
                    ),
                    DropdownMenuItem(
                      value: NimmyLanguage.hinglish,
                      child: Text('Hinglish'),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // 7. Privacy & Permissions
          _Section(
            title: '7. Privacy & Data Control',
            children: [
              if (ownerLock != null && !ownerLock.phoneOnly)
                SwitchListTile(
                  secondary: const Icon(Icons.phonelink_lock_outlined),
                  title: const Text('App lock'),
                  subtitle: const Text(
                    'Optional phone PIN or biometric check when Nimmy opens. No separate app password.',
                  ),
                  value: ownerLock.appLockEnabled,
                  onChanged:
                      !ownerLock.supportsAppLockPreference ||
                          ownerLock.authenticating
                      ? null
                      : (enabled) async {
                          final accepted = await ownerLock.setAppLockEnabled(
                            enabled,
                          );
                          if (!accepted && context.mounted) {
                            NimmySnackbar.showError(
                              context,
                              ownerLock.error ??
                                  'App lock was not changed. Try again.',
                            );
                          }
                        },
                ),
              if (ownerLock?.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    ownerLock!.error!,
                    key: const Key('app-lock-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (ownerLock?.appLockEnabled == true)
                _SettingsTile(
                  icon: Icons.lock_outline,
                  title: 'Lock Nimmy now',
                  subtitle: 'Hide private data and stop this voice interaction',
                  onTap: ownerLock!.lock,
                ),
              _SettingsTile(
                icon: Icons.shield_outlined,
                title: 'Permissions',
                subtitle: 'Microphone, notification & overlay checks',
                onTap: () => context.push('/permissions'),
              ),
              _SettingsTile(
                icon: Icons.auto_awesome_outlined,
                title: 'Saved Memory Vault',
                subtitle: '${controller.memories.length} explicitly saved',
                onTap: () => context.go('/memory'),
              ),
              _SettingsTile(
                icon: Icons.history_rounded,
                title: 'Action Audit History',
                subtitle:
                    '${controller.auditEvents.length} audit events logged',
                onTap: () => context.push('/audit'),
              ),
              _SettingsTile(
                icon: Icons.cloud_off_outlined,
                title: 'Cloud Sync State',
                subtitle: controller.isLocalOnly
                    ? 'Stored on this device • cloud sync paused'
                    : 'Cloud repository connected • delivery status unavailable',
                badge: controller.isLocalOnly ? 'LOCAL' : 'CONNECTED',
              ),
            ],
          ),

          // 8. Battery
          _Section(
            title: '8. Battery & Performance',
            children: [
              for (final mode in const [
                ('Full Performance', Icons.bolt_rounded, 'Keep the companion animated.'),
                ('Battery Saver', Icons.battery_saver_rounded, 'Pause idle movement. Keep voice and chat available.'),
                ('Auto Battery Saver', Icons.battery_charging_full_rounded, 'Follow Android Battery Saver.'),
              ])
                if (companion?.allowBatterySaver != false ||
                    mode.$1 == 'Full Performance')
                Builder(builder: (context) {
                  final auto = mode.$1 == 'Auto Battery Saver';
                  final saver = mode.$1 == 'Battery Saver';
                  final selected = auto
                      ? cfg.autoBatterySaver
                      : !cfg.autoBatterySaver && cfg.batterySaverAnimation == saver;
                  final status = switch (companion?.systemSaver) {
                    true => 'Saving battery',
                    false => 'Full performance',
                    null => 'System status unavailable',
                  };
                  return ListTile(
                    leading: Icon(mode.$2),
                    title: Text(mode.$1),
                    subtitle: Text(auto && selected ? '${mode.$3} $status' : mode.$3),
                    selected: selected,
                    trailing: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off),
                    onTap: () => save(cfg.copyWith(
                      autoBatterySaver: auto,
                      batterySaverAnimation: saver,
                      bounceEnabled: true,
                    )),
                  );
                }),
            ],
          ),

          // 9. Notifications
          _Section(
            title: '9. Notifications',
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('Reminder Alerts'),
                subtitle: const Text(
                  'Deliver scheduled reminder notifications',
                ),
                value: cfg.reminderAlertsEnabled,
                onChanged: (v) => save(cfg.copyWith(reminderAlertsEnabled: v)),
              ),
              _SettingsTile(
                icon: Icons.alarm_rounded,
                title: 'Manage Reminders',
                subtitle: '${controller.pendingReminderCount} active reminders',
                onTap: () => context.push('/reminders'),
              ),
            ],
          ),

          // 10. Accessibility
          _Section(
            title: '10. Accessibility',
            children: [
              _SettingsTile(
                icon: Icons.accessibility_new_rounded,
                title: 'Font Scaling & Motion',
                subtitle:
                    'Text scale ${MediaQuery.textScalerOf(context).scale(1.0).toStringAsFixed(1)}x • System reduced motion ${MediaQuery.disableAnimationsOf(context) ? "ON" : "OFF"}',
              ),
            ],
          ),

          // 11. Advanced & About
          _Section(
            title: '11. Advanced & About',
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.bug_report_outlined),
                title: const Text('Developer Diagnostics'),
                subtitle: Text(
                  cfg.developerDiagnostics
                      ? 'AI Brain: ${controller.aiBrainReachable ? "live" : "offline"} • Overlay: ${companion?.systemOverlayRunning == true ? "on" : "off"} • User: ${controller.isLocalOnly ? "local" : "cloud"}'
                      : 'Show live runtime diagnostics & engine status',
                ),
                value: cfg.developerDiagnostics,
                onChanged: (v) => save(cfg.copyWith(developerDiagnostics: v)),
              ),
              _SettingsTile(
                icon: Icons.restore_rounded,
                title: 'Reset Bubble Customization',
                subtitle: 'Restore default Magic Blue droplet settings',
                onTap: () async {
                  await companion?.resetDefaults();
                  if (context.mounted) {
                    NimmySnackbar.showSuccess(
                      context,
                      'Nimmy companion defaults restored.',
                    );
                  }
                },
              ),
              const _SettingsTile(
                icon: Icons.info_outline_rounded,
                title: 'About Nimmy Jadugar',
                subtitle: 'Version 1.2.0 • Personal Android assistant',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: NimmySpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: NimmySpacing.xs),
            child: Text(
              title.toUpperCase(),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(letterSpacing: 1.1, fontWeight: FontWeight.w700),
            ),
          ),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: List.generate(children.length * 2 - 1, (index) {
                if (index.isOdd) {
                  return const Divider(indent: 58);
                }
                return children[index ~/ 2];
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: NimmyColors.purpleLight),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: badge != null
          ? StatusBadge(label: badge!)
          : onTap != null
          ? const Icon(Icons.chevron_right_rounded)
          : null,
    );
  }
}
