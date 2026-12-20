import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/state/companion_settings_controller.dart';
import '../../models/companion_config.dart';
import 'aurora_bloom_orb.dart';
import 'companion_orb_widget.dart';
import 'hydro_droplet_orb.dart';
import 'holographic_wire_orb.dart';
import 'purple_companion_portrait.dart';

export '../../models/nimmy_state.dart';

/// Shared orb facade. Null audio means activity only, not an invented meter.
class NimmyOrbWidget extends StatelessWidget {
  const NimmyOrbWidget({
    super.key,
    this.size = 180,
    this.state = NimmyOrbState.idle,
    this.onTap,
    this.audioLevel,
    this.style,
    this.dragDeformation,
    this.hydroShell = true,
    this.showEyes = true,
    this.showHat,
    this.peeking = false,
    this.slimeTheme,
    this.slimeHat,
    this.eyeStyle,
    this.slimeMood,
    this.sleepMode,
    this.holographic = false,
    this.auroraBloom = false,
  });

  final double size;
  final NimmyOrbState state;
  final VoidCallback? onTap;
  final double? audioLevel;
  final NimmyOrbStyle? style;
  final Offset? dragDeformation;
  final bool hydroShell;
  final bool showEyes;
  final bool? showHat;
  final bool peeking;
  final SlimeTheme? slimeTheme;
  final SlimeHat? slimeHat;
  final SlimeEyeStyle? eyeStyle;
  final SlimeMood? slimeMood;
  final bool? sleepMode;
  final bool holographic;
  final bool auroraBloom;

  @override
  Widget build(BuildContext context) {
    final cfg =
        context.watch<CompanionSettingsController?>()?.config ??
        const NimmyCompanionConfig();
    if (auroraBloom) {
      return AuroraBloomOrb(
        size: size,
        state: state,
        audioLevel: audioLevel,
        onTap: onTap,
        motionEnabled: cfg.bounceEnabled,
        blinkEnabled: cfg.blinkEnabled,
        animationSpeed: cfg.animationSpeed,
        powerSave: cfg.batterySaverAnimation,
      );
    }
    if (holographic) {
      return HolographicWireOrb(size: size, state: state, audioLevel: audioLevel,
        onTap: onTap, reduceMotion: cfg.batterySaverAnimation);
    }
    if ((style ?? cfg.orbStyle) == NimmyOrbStyle.purpleModel) {
      return PurpleCompanionPortrait(
        size: size,
        state: state,
        onTap: onTap,
        audioLevel: audioLevel,
        motionEnabled: cfg.bounceEnabled,
        animationSpeed: cfg.animationSpeed,
        powerSave: cfg.batterySaverAnimation,
      );
    }
    if ((style ?? cfg.orbStyle) == NimmyOrbStyle.companion) {
      return CompanionOrbWidget(
        size: size,
        state: state,
        onTap: onTap,
        audioLevel: audioLevel?.isFinite == true ? audioLevel! : 0,
        hydroShell: hydroShell,
        showEyes: showEyes,
        showHat: showHat,
        peeking: peeking,
        slimeTheme: slimeTheme,
        slimeHat: slimeHat,
        eyeStyle: eyeStyle,
        slimeMood: slimeMood,
        sleepMode: sleepMode,
      );
    }
    return HydroDropletOrb(
      size: size,
      state: state,
      onTap: onTap,
      audioLevel: audioLevel,
      dragDeformation: dragDeformation,
      theme: slimeTheme ?? cfg.theme,
      animationSpeed: cfg.animationSpeed,
      breathingEnabled: cfg.bounceEnabled,
      followTouch: cfg.followTouch,
      batterySaver: cfg.batterySaverAnimation,
    );
  }
}
