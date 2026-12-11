import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../models/companion_config.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';
import '../nimmy_orb/hydro_droplet_orb.dart';

/// Appearance preview never mutates the live assistant or starts a microphone.
class BubbleStudioScreen extends StatefulWidget {
  const BubbleStudioScreen({super.key});
  @override
  State<BubbleStudioScreen> createState() => _BubbleStudioScreenState();
}

class _BubbleStudioScreenState extends State<BubbleStudioScreen> {
  NimmyOrbState _previewState = NimmyOrbState.idle;
  bool _saving = false;
  String? _saveError;

  Future<void> _save(Future<void> Function() operation) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await operation();
    } catch (_) {
      if (mounted) {
        _saveError = 'This preference could not be saved. Please retry.';
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<CompanionSettingsController>();
    final cfg = settings.config;
    final isModel = cfg.orbStyle == NimmyOrbStyle.purpleModel;
    return Scaffold(
      backgroundColor: const Color(0xFF071115),
      appBar: AppBar(
        title: const Text('Bubble Studio'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : () => _save(settings.resetDefaults),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Reset'),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
          children: [
            if (_saveError != null || settings.settingsError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _saveError ?? settings.settingsError!,
                  key: const Key('companion-settings-error'),
                  style: const TextStyle(color: Color(0xFFFDBA74)),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF0A181E),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF244047)),
              ),
              child: Column(
                children: [
                  const Text(
                    'VISUAL PREVIEW',
                    style: TextStyle(
                      color: Color(0xFF87BBC2),
                      letterSpacing: 1.8,
                      fontSize: 11,
                    ),
                  ),
                  const Text(
                    'Microphone off',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  NimmyOrbWidget(
                    size: cfg.bubbleSize * 2.5,
                    state: _previewState,
                    onTap: () {
                      const states = [
                        NimmyOrbState.idle,
                        NimmyOrbState.listening,
                        NimmyOrbState.thinking,
                        NimmyOrbState.speaking,
                        NimmyOrbState.success,
                      ];
                      setState(
                        () => _previewState =
                            states[(states.indexOf(_previewState) + 1) %
                                states.length],
                      );
                    },
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final state in const [
                        NimmyOrbState.idle,
                        NimmyOrbState.listening,
                        NimmyOrbState.thinking,
                        NimmyOrbState.speaking,
                        NimmyOrbState.success,
                      ])
                        ChoiceChip(
                          label: Text(nimmyOrbStatusLabel(state)),
                          selected: _previewState == state,
                          onSelected: (_) =>
                              setState(() => _previewState = state),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              key: const Key('open-3d-companion'),
              onPressed: () => context.push('/companion'),
              icon: const Icon(Icons.view_in_ar_outlined),
              label: const Text('View 3D companion'),
            ),
            if (isModel) ...[
              const SizedBox(height: 8),
              const Text(
                'This portrait comes from your purple 3D model. Open the 3D view to rotate it. Its facial expression and accessories are fixed.',
                style: TextStyle(color: Colors.white70, height: 1.5),
              ),
            ],
            const SizedBox(height: 20),
            const _StudioHeader(title: 'Orb style'),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in const [
                  (NimmyOrbStyle.purpleModel, 'Purple AI'),
                  (NimmyOrbStyle.droplets, 'Water droplets'),
                  (NimmyOrbStyle.companion, 'Character'),
                ])
                  ChoiceChip(
                    label: Text(entry.$2),
                    selected: cfg.orbStyle == entry.$1,
                    onSelected: _saving
                        ? null
                        : (_) => _save(
                            () => settings.update(
                              cfg.copyWith(orbStyle: entry.$1),
                            ),
                          ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            if (!isModel) ...[
              const _StudioHeader(title: 'Color Theme'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final theme in SlimeTheme.values)
                    ChoiceChip(
                      avatar: CircleAvatar(
                        backgroundColor: theme.primary,
                        radius: 8,
                      ),
                      label: Text(theme.label),
                      selected: cfg.theme == theme,
                      onSelected: (_) =>
                          settings.update(cfg.copyWith(theme: theme)),
                    ),
                ],
              ),
              const SizedBox(height: 22),
            ],
            if (cfg.orbStyle == NimmyOrbStyle.companion) ...[
              const _StudioHeader(title: 'Character accessories'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in const [
                    (SlimeHat.auto, 'Auto on Active'),
                    (SlimeHat.wizardHat, 'Jadugar Hat'),
                    (SlimeHat.crown, 'Royal Crown'),
                    (SlimeHat.sunHat, 'Sun Hat'),
                    (SlimeHat.partyHat, 'Party Hat'),
                    (SlimeHat.none, 'Bare Droplet'),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: cfg.hat == entry.$1,
                      onSelected: (_) =>
                          settings.update(cfg.copyWith(hat: entry.$1)),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              const _StudioHeader(title: 'Eye Expression Style'),
              SegmentedButton<SlimeEyeStyle>(
                segments: const [
                  ButtonSegment(
                    value: SlimeEyeStyle.starry,
                    label: Text('Starry'),
                  ),
                  ButtonSegment(
                    value: SlimeEyeStyle.chibi,
                    label: Text('Chibi'),
                  ),
                  ButtonSegment(
                    value: SlimeEyeStyle.happy,
                    label: Text('Happy'),
                  ),
                ],
                selected: {cfg.eyeStyle},
                onSelectionChanged: (s) =>
                    settings.update(cfg.copyWith(eyeStyle: s.first)),
              ),
              const SizedBox(height: 20),
              const _StudioHeader(title: 'Expression'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mood in SlimeMood.values)
                    ChoiceChip(
                      label: Text(mood.name),
                      selected: cfg.mood == mood,
                      onSelected: (_) => settings.update(
                        cfg.copyWith(
                          mood: mood,
                          sleepModeEnabled: mood == SlimeMood.sleeping,
                        ),
                      ),
                    ),
                ],
              ),
              SwitchListTile(
                title: const Text('Blink'),
                value: cfg.blinkEnabled,
                onChanged: (v) =>
                    settings.update(cfg.copyWith(blinkEnabled: v)),
              ),
              SwitchListTile(
                title: const Text('Sleep Mode (Zzz)'),
                value: cfg.sleepModeEnabled,
                onChanged: (v) =>
                    settings.update(cfg.copyWith(sleepModeEnabled: v)),
              ),
            ],
            const SizedBox(height: 16),
            _StudioHeader(title: 'Bubble Size: ${cfg.bubbleSize.round()} px'),
            Slider(
              value: cfg.bubbleSize,
              min: 56,
              max: 96,
              divisions: 8,
              label: '${cfg.bubbleSize.round()} px',
              onChanged: (v) => settings.update(cfg.copyWith(bubbleSize: v)),
            ),
            if (!isModel) ...[
              _StudioHeader(
                title:
                    'Animation Speed: ${cfg.animationSpeed.toStringAsFixed(1)}x',
              ),
              Slider(
                value: cfg.animationSpeed,
                min: 0.5,
                max: 1.8,
                divisions: 13,
                onChanged: (v) =>
                    settings.update(cfg.copyWith(animationSpeed: v)),
              ),
            ],
            SwitchListTile(
              title: const Text('Breathing motion'),
              value: cfg.bounceEnabled,
              onChanged: (v) => settings.update(cfg.copyWith(bounceEnabled: v)),
            ),
            if (!isModel)
              SwitchListTile(
                title: const Text('Follow touch'),
                value: cfg.followTouch,
                onChanged: (v) => settings.update(cfg.copyWith(followTouch: v)),
              ),
            const Text(
              'Reduced motion and battery-saver animation pause continuous movement.',
              style: TextStyle(color: Colors.white54, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioHeader extends StatelessWidget {
  const _StudioHeader({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Text(
    title.toUpperCase(),
    style: Theme.of(context).textTheme.labelMedium?.copyWith(
      letterSpacing: 1.1,
      fontWeight: FontWeight.w700,
      color: const Color(0xFF9BD3D8),
    ),
  );
}
