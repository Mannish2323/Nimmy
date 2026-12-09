import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../core/state/nimmy_controller.dart';
import '../../models/companion_config.dart';
import '../nimmy_orb/nimmy_orb_widget.dart';

/// Bubble Studio: customize Nimmy's theme, wizard hats/skins, eye expressions,
/// bubble size, animation speed, mood, and sleep state with real local persistence.
class BubbleStudioScreen extends StatelessWidget {
  const BubbleStudioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsController = context.watch<CompanionSettingsController>();
    final nimmyController = context.watch<NimmyController>();
    final cfg = settingsController.config;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bubble Studio'),
        actions: [
          TextButton.icon(
            onPressed: () => settingsController.resetDefaults(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          // Live Interactive Nimmy Jadugar Preview Stage
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  cfg.theme.primary.withValues(alpha: 0.22),
                  cfg.theme.deep.withValues(alpha: 0.45),
                  const Color(0xFF090F20),
                ],
              ),
              border: Border.all(
                color: cfg.theme.primary.withValues(alpha: 0.45),
                width: 1.5,
              ),
            ),
            child: Column(
              children: [
                NimmyOrbWidget(
                  size: cfg.bubbleSize * 2.2,
                  state: nimmyController.orbState,
                  onTap: () {
                    const order = [
                      NimmyOrbState.idle,
                      NimmyOrbState.listening,
                      NimmyOrbState.thinking,
                      NimmyOrbState.speaking,
                      NimmyOrbState.success,
                    ];
                    final nextIdx =
                        (order.indexOf(nimmyController.orbState) + 1) %
                        order.length;
                    nimmyController.setOrbState(order[nextIdx]);
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  '${cfg.theme.label} • ${cfg.mood.name.toUpperCase()}',
                  style: TextStyle(
                    color: cfg.theme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  cfg.sleepModeEnabled
                      ? 'Sleep Mode Active (Zzz) — tap Nimmy to preview reactions'
                      : 'Tap Nimmy to test state expressions',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          _StudioHeader(title: 'Color Theme'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: SlimeTheme.values.map((theme) {
              final selected = cfg.theme == theme;
              return ChoiceChip(
                avatar: CircleAvatar(backgroundColor: theme.primary, radius: 8),
                label: Text(theme.label),
                selected: selected,
                onSelected: (_) =>
                    settingsController.update(cfg.copyWith(theme: theme)),
              );
            }).toList(),
          ),
          const SizedBox(height: 22),

          _StudioHeader(title: 'Wizard Hats & Skins'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              (SlimeHat.auto, 'Auto on Active'),
              (SlimeHat.wizardHat, 'Jadugar Hat'),
              (SlimeHat.crown, 'Royal Crown'),
              (SlimeHat.sunHat, 'Sun Hat'),
              (SlimeHat.partyHat, 'Party Hat'),
              (SlimeHat.none, 'Bare Droplet'),
            ].map((entry) {
              return ChoiceChip(
                label: Text(entry.$2),
                selected: cfg.hat == entry.$1,
                onSelected: (_) =>
                    settingsController.update(cfg.copyWith(hat: entry.$1)),
              );
            }).toList(),
          ),
          const SizedBox(height: 22),

          _StudioHeader(title: 'Eye Expression Style'),
          const SizedBox(height: 10),
          SegmentedButton<SlimeEyeStyle>(
            segments: const [
              ButtonSegment(value: SlimeEyeStyle.starry, label: Text('Starry')),
              ButtonSegment(value: SlimeEyeStyle.chibi, label: Text('Chibi')),
              ButtonSegment(value: SlimeEyeStyle.happy, label: Text('Happy')),
            ],
            selected: {cfg.eyeStyle},
            onSelectionChanged: (set) => settingsController.update(
              cfg.copyWith(eyeStyle: set.first),
            ),
          ),
          const SizedBox(height: 22),

          _StudioHeader(title: 'Bubble States (9 Expressions)'),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.95,
            children: SlimeMood.values.map((m) {
              final selected = cfg.mood == m;
              return InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => settingsController.update(
                  cfg.copyWith(
                    mood: m,
                    sleepModeEnabled: m == SlimeMood.sleeping,
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: selected
                        ? cfg.theme.primary.withValues(alpha: 0.22)
                        : Colors.white.withValues(alpha: 0.04),
                    border: Border.all(
                      color: selected
                          ? cfg.theme.primary
                          : Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      NimmyOrbWidget(
                        size: 52,
                        state: nimmyController.orbState,
                        slimeTheme: cfg.theme,
                        slimeHat: cfg.hat,
                        eyeStyle: cfg.eyeStyle,
                        slimeMood: m,
                        sleepMode: m == SlimeMood.sleeping,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        m.name,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            title: const Text('Sleep Mode (Zzz)'),
            subtitle: const Text('Soft resting eyes until awakened'),
            value: cfg.sleepModeEnabled,
            onChanged: (v) =>
                settingsController.update(cfg.copyWith(sleepModeEnabled: v)),
          ),
          const SizedBox(height: 16),

          _StudioHeader(title: 'Bubble Size: ${cfg.bubbleSize.round()} px'),
          Slider(
            value: cfg.bubbleSize,
            min: 56,
            max: 96,
            divisions: 8,
            label: '${cfg.bubbleSize.round()} px',
            onChanged: (v) =>
                settingsController.update(cfg.copyWith(bubbleSize: v)),
          ),

          _StudioHeader(
            title: 'Animation Speed: ${cfg.animationSpeed.toStringAsFixed(1)}x',
          ),
          Slider(
            value: cfg.animationSpeed,
            min: 0.5,
            max: 1.8,
            divisions: 13,
            label: '${cfg.animationSpeed.toStringAsFixed(1)}x',
            onChanged: (v) =>
                settingsController.update(cfg.copyWith(animationSpeed: v)),
          ),
        ],
      ),
    );
  }
}

class _StudioHeader extends StatelessWidget {
  const _StudioHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        letterSpacing: 1.1,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF7DD3FC),
      ),
    );
  }
}
