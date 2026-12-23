import 'package:flutter/material.dart';

enum NimmyOrbStyle { droplets, companion, purpleModel }

enum SlimeTheme { magicBlue, purpleMagic, aquaGreen, darkNeon }

enum SlimeHat { auto, wizardHat, none, crown, sunHat, partyHat }

enum SlimeEyeStyle { starry, chibi, happy }

enum SlimeMood {
  happy,
  excited,
  thinking,
  sleeping,
  surprised,
  sad,
  love,
  angry,
  winking,
}

enum NimmyLanguage { english, hindi, hinglish }

enum AiResponseStyle { concise, balanced, friendly }

extension SlimeThemePalette on SlimeTheme {
  String get label => switch (this) {
    SlimeTheme.magicBlue => 'Magic Blue',
    SlimeTheme.purpleMagic => 'Purple Magic',
    SlimeTheme.aquaGreen => 'Aqua Green',
    SlimeTheme.darkNeon => 'Dark Neon',
  };

  Color get primary => switch (this) {
    SlimeTheme.magicBlue => const Color(0xFF38BDF8),
    SlimeTheme.purpleMagic => const Color(0xFFA855F7),
    SlimeTheme.aquaGreen => const Color(0xFF2DD4BF),
    SlimeTheme.darkNeon => const Color(0xFF6366F1),
  };

  Color get deep => switch (this) {
    SlimeTheme.magicBlue => const Color(0xFF0284C7),
    SlimeTheme.purpleMagic => const Color(0xFF6D28D9),
    SlimeTheme.aquaGreen => const Color(0xFF059669),
    SlimeTheme.darkNeon => const Color(0xFF0F172A),
  };

  Color get accent => switch (this) {
    SlimeTheme.magicBlue => const Color(0xFFFBBF24),
    SlimeTheme.purpleMagic => const Color(0xFFF472B6),
    SlimeTheme.aquaGreen => const Color(0xFFA7F3D0),
    SlimeTheme.darkNeon => const Color(0xFF22D3EE),
  };
}

class NimmyCompanionConfig {
  static const defaultAssistantName = 'Nimmy';

  static bool isValidAssistantName(String value) {
    final name = value.trim();
    return name.isNotEmpty && name.runes.length <= 24 &&
        RegExp(r"^[\p{L}\p{N}][\p{L}\p{M}\p{N} '’-]*$", unicode: true)
            .hasMatch(name);
  }

  static String normalizeAssistantName(Object? value) =>
      value is String && isValidAssistantName(value)
          ? value.trim()
          : defaultAssistantName;

  const NimmyCompanionConfig({
    this.assistantName = defaultAssistantName,
    this.orbStyle = NimmyOrbStyle.purpleModel,
    this.theme = SlimeTheme.magicBlue,
    this.hat = SlimeHat.auto,
    this.eyeStyle = SlimeEyeStyle.starry,
    this.mood = SlimeMood.happy,
    this.bubbleSize = 74.0,
    this.animationSpeed = 1.0,
    this.blinkEnabled = true,
    this.bounceEnabled = true,
    this.sleepModeEnabled = false,
    this.followTouch = true,
    this.autoEdgeSnap = true,
    this.floatingBubbleEnabled = true,
    this.systemOverlayEnabled = false,
    this.voiceTtsEnabled = true,
    this.soundEffectsEnabled = true,
    this.vibrationHaptics = true,
    this.voiceVolume = 0.85,
    this.responseStyle = AiResponseStyle.balanced,
    this.confirmBeforeActions = true,
    this.language = NimmyLanguage.english,
    this.batterySaverAnimation = false,
    this.autoBatterySaver = false,
    this.reminderAlertsEnabled = true,
    this.developerDiagnostics = false,
  });

  final String assistantName;
  final NimmyOrbStyle orbStyle;
  final SlimeTheme theme;
  final SlimeHat hat;
  final SlimeEyeStyle eyeStyle;
  final SlimeMood mood;
  final double bubbleSize;
  final double animationSpeed;
  final bool blinkEnabled;
  final bool bounceEnabled;
  final bool sleepModeEnabled;
  final bool followTouch;
  final bool autoEdgeSnap;
  final bool floatingBubbleEnabled;
  final bool systemOverlayEnabled;
  final bool voiceTtsEnabled;
  final bool soundEffectsEnabled;
  final bool vibrationHaptics;
  final double voiceVolume;
  final AiResponseStyle responseStyle;
  final bool confirmBeforeActions;
  final NimmyLanguage language;
  final bool batterySaverAnimation;
  final bool autoBatterySaver;
  final bool reminderAlertsEnabled;
  final bool developerDiagnostics;

  NimmyCompanionConfig copyWith({
    String? assistantName,
    NimmyOrbStyle? orbStyle,
    SlimeTheme? theme,
    SlimeHat? hat,
    SlimeEyeStyle? eyeStyle,
    SlimeMood? mood,
    double? bubbleSize,
    double? animationSpeed,
    bool? blinkEnabled,
    bool? bounceEnabled,
    bool? sleepModeEnabled,
    bool? followTouch,
    bool? autoEdgeSnap,
    bool? floatingBubbleEnabled,
    bool? systemOverlayEnabled,
    bool? voiceTtsEnabled,
    bool? soundEffectsEnabled,
    bool? vibrationHaptics,
    double? voiceVolume,
    AiResponseStyle? responseStyle,
    bool? confirmBeforeActions,
    NimmyLanguage? language,
    bool? batterySaverAnimation,
    bool? autoBatterySaver,
    bool? reminderAlertsEnabled,
    bool? developerDiagnostics,
  }) {
    return NimmyCompanionConfig(
      assistantName: normalizeAssistantName(assistantName ?? this.assistantName),
      orbStyle: orbStyle ?? this.orbStyle,
      theme: theme ?? this.theme,
      hat: hat ?? this.hat,
      eyeStyle: eyeStyle ?? this.eyeStyle,
      mood: mood ?? this.mood,
      bubbleSize: (bubbleSize ?? this.bubbleSize).clamp(56.0, 96.0),
      animationSpeed: (animationSpeed ?? this.animationSpeed).clamp(0.5, 1.8),
      blinkEnabled: blinkEnabled ?? this.blinkEnabled,
      bounceEnabled: bounceEnabled ?? this.bounceEnabled,
      sleepModeEnabled: sleepModeEnabled ?? this.sleepModeEnabled,
      followTouch: followTouch ?? this.followTouch,
      autoEdgeSnap: autoEdgeSnap ?? this.autoEdgeSnap,
      floatingBubbleEnabled:
          floatingBubbleEnabled ?? this.floatingBubbleEnabled,
      systemOverlayEnabled: systemOverlayEnabled ?? this.systemOverlayEnabled,
      voiceTtsEnabled: voiceTtsEnabled ?? this.voiceTtsEnabled,
      soundEffectsEnabled: soundEffectsEnabled ?? this.soundEffectsEnabled,
      vibrationHaptics: vibrationHaptics ?? this.vibrationHaptics,
      voiceVolume: (voiceVolume ?? this.voiceVolume).clamp(0.0, 1.0),
      responseStyle: responseStyle ?? this.responseStyle,
      confirmBeforeActions: confirmBeforeActions ?? this.confirmBeforeActions,
      language: language ?? this.language,
      autoBatterySaver: autoBatterySaver ?? this.autoBatterySaver,
      batterySaverAnimation:
          batterySaverAnimation ?? this.batterySaverAnimation,
      reminderAlertsEnabled:
          reminderAlertsEnabled ?? this.reminderAlertsEnabled,
      developerDiagnostics: developerDiagnostics ?? this.developerDiagnostics,
    );
  }

  Map<String, dynamic> toJson() => {
    'assistantName': assistantName,
    'orbStyle': orbStyle.name,
    'theme': theme.name,
    'hat': hat.name,
    'eyeStyle': eyeStyle.name,
    'mood': mood.name,
    'bubbleSize': bubbleSize,
    'animationSpeed': animationSpeed,
    'blinkEnabled': blinkEnabled,
    'bounceEnabled': bounceEnabled,
    'sleepModeEnabled': sleepModeEnabled,
    'followTouch': followTouch,
    'autoEdgeSnap': autoEdgeSnap,
    'floatingBubbleEnabled': floatingBubbleEnabled,
    'systemOverlayEnabled': systemOverlayEnabled,
    'voiceTtsEnabled': voiceTtsEnabled,
    'soundEffectsEnabled': soundEffectsEnabled,
    'vibrationHaptics': vibrationHaptics,
    'voiceVolume': voiceVolume,
    'responseStyle': responseStyle.name,
    'confirmBeforeActions': confirmBeforeActions,
    'language': language.name,
    'autoBatterySaver': autoBatterySaver,
    'batterySaverAnimation': !autoBatterySaver && batterySaverAnimation,
    'reminderAlertsEnabled': reminderAlertsEnabled,
    'developerDiagnostics': developerDiagnostics,
  };

  factory NimmyCompanionConfig.fromJson(Map<String, dynamic> json) {
    T enumValue<T extends Enum>(List<T> values, Object? raw, T fallback) {
      if (raw is String) {
        for (final v in values) {
          if (v.name == raw) return v;
        }
      }
      return fallback;
    }

    return const NimmyCompanionConfig().copyWith(
      assistantName: normalizeAssistantName(json['assistantName']),
      orbStyle: enumValue(
        NimmyOrbStyle.values,
        json['orbStyle'],
        NimmyOrbStyle.purpleModel,
      ),
      theme: enumValue(SlimeTheme.values, json['theme'], SlimeTheme.magicBlue),
      hat: enumValue(SlimeHat.values, json['hat'], SlimeHat.auto),
      eyeStyle: enumValue(
        SlimeEyeStyle.values,
        json['eyeStyle'],
        SlimeEyeStyle.starry,
      ),
      mood: enumValue(SlimeMood.values, json['mood'], SlimeMood.happy),
      bubbleSize: (json['bubbleSize'] as num?)?.toDouble() ?? 74.0,
      animationSpeed: (json['animationSpeed'] as num?)?.toDouble() ?? 1.0,
      blinkEnabled: json['blinkEnabled'] as bool? ?? true,
      bounceEnabled: json['bounceEnabled'] as bool? ?? true,
      sleepModeEnabled: json['sleepModeEnabled'] as bool? ?? false,
      followTouch: json['followTouch'] as bool? ?? true,
      autoEdgeSnap: json['autoEdgeSnap'] as bool? ?? true,
      floatingBubbleEnabled: json['floatingBubbleEnabled'] as bool? ?? true,
      systemOverlayEnabled: json['systemOverlayEnabled'] as bool? ?? false,
      voiceTtsEnabled: json['voiceTtsEnabled'] as bool? ?? true,
      soundEffectsEnabled: json['soundEffectsEnabled'] as bool? ?? true,
      vibrationHaptics: json['vibrationHaptics'] as bool? ?? true,
      voiceVolume: (json['voiceVolume'] as num?)?.toDouble() ?? 0.85,
      responseStyle: enumValue(
        AiResponseStyle.values,
        json['responseStyle'],
        AiResponseStyle.balanced,
      ),
      confirmBeforeActions: json['confirmBeforeActions'] as bool? ?? true,
      language: enumValue(
        NimmyLanguage.values,
        json['language'],
        NimmyLanguage.english,
      ),
      batterySaverAnimation: json['batterySaverAnimation'] as bool? ?? false,
      autoBatterySaver: json['autoBatterySaver'] as bool? ?? false,
      reminderAlertsEnabled: json['reminderAlertsEnabled'] as bool? ?? true,
      developerDiagnostics: json['developerDiagnostics'] as bool? ?? false,
    );
  }
}
