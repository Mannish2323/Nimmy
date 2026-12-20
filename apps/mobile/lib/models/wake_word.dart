enum WakeWordStatus {
  unsupported,
  stopped,
  starting,
  active,
  paused,
  wakeDetected,
  error,
}

WakeWordStatus wakeWordStatusFromWire(Object? value) {
  return switch (value?.toString()) {
    'stopped' => WakeWordStatus.stopped,
    'starting' => WakeWordStatus.starting,
    'active' => WakeWordStatus.active,
    'paused' => WakeWordStatus.paused,
    'wake_detected' => WakeWordStatus.wakeDetected,
    'error' => WakeWordStatus.error,
    _ => WakeWordStatus.unsupported,
  };
}

class WakeWordCapabilities {
  const WakeWordCapabilities({
    required this.supported,
    required this.local,
    required this.serviceRunning,
    required this.status,
    required this.microphonePermission,
    required this.notificationPermission,
    required this.modelInstalled,
    required this.featureModelsInstalled,
    required this.missingAssets,
    required this.phrases,
    required this.requiresVisibleNotification,
    required this.canAutoStartAfterBoot,
    this.modelValidated = false,
    this.modelVersion,
    this.modelStatus = 'unverified',
    this.validationError,
    this.handsFree = false,
    this.speechLocale = "hi-IN",
    this.experimental = true,
    this.recommendedThreshold = 0.5,
    this.activationScope = 'foreground_owner_unlocked',
    this.generation,
  });

  const WakeWordCapabilities.unavailable()
    : supported = false,
      local = false,
      serviceRunning = false,
      status = WakeWordStatus.unsupported,
      microphonePermission = false,
      notificationPermission = false,
      modelInstalled = false,
      featureModelsInstalled = false,
      missingAssets = const [],
      phrases = const ['Hey Nimmy', 'Nimmy'],
      requiresVisibleNotification = true,
      canAutoStartAfterBoot = false,
      modelValidated = false,
      modelVersion = null,
      modelStatus = 'unverified',
      validationError = null,
      handsFree = false,
      speechLocale = "hi-IN",
      experimental = true,
      recommendedThreshold = 0.5,
      activationScope = 'foreground_owner_unlocked',
      generation = null;

  final bool supported;
  final bool local;
  final bool serviceRunning;
  final WakeWordStatus status;
  final bool microphonePermission;
  final bool notificationPermission;
  final bool modelInstalled;
  final bool featureModelsInstalled;
  final List<String> missingAssets;
  final List<String> phrases;
  final bool requiresVisibleNotification;
  final bool canAutoStartAfterBoot;
  final bool modelValidated;
  final String? modelVersion;
  final String modelStatus;
  final String? validationError;
  final bool handsFree;
  final String speechLocale;
  final bool experimental;
  final double recommendedThreshold;
  final String activationScope;
  final int? generation;

  bool get ready =>
      supported &&
      local &&
      microphonePermission &&
      notificationPermission &&
      modelInstalled &&
      featureModelsInstalled &&
      modelValidated &&
      modelStatus == 'validated';

  factory WakeWordCapabilities.fromMap(Map<Object?, Object?> map) {
    return WakeWordCapabilities(
      supported: map['supported'] == true,
      local: map['local'] == true,
      serviceRunning: map['serviceRunning'] == true,
      status: wakeWordStatusFromWire(map['status']),
      microphonePermission: map['microphonePermission'] == true,
      notificationPermission: map['notificationPermission'] == true,
      modelInstalled: map['modelInstalled'] == true,
      featureModelsInstalled: map['featureModelsInstalled'] == true,
      missingAssets: (map['missingAssets'] as List? ?? const [])
          .map((item) => item.toString())
          .toList(growable: false),
      phrases: (map['phrases'] as List? ?? const ['Hey Nimmy', 'Nimmy'])
          .map((item) => item.toString())
          .toList(growable: false),
      requiresVisibleNotification: map['requiresVisibleNotification'] != false,
      canAutoStartAfterBoot: map['canAutoStartAfterBoot'] == true,
      modelValidated: map['modelValidated'] == true,
      modelVersion: map['modelVersion']?.toString(),
      modelStatus: map['modelStatus']?.toString() ?? 'unverified',
      validationError: map['validationError']?.toString(),
      handsFree: map['handsFree'] == true,
      speechLocale: map['speechLocale'] == 'en-IN' ? 'en-IN' : 'hi-IN',
      experimental: map['experimental'] != false,
      recommendedThreshold:
          (map['recommendedThreshold'] as num?)?.toDouble() ?? 0.5,
      activationScope:
          map['activationScope']?.toString() ?? 'foreground_owner_unlocked',
      generation: (map['generation'] as num?)?.toInt(),
    );
  }
}

class WakeWordEvent {
  const WakeWordEvent({
    required this.type,
    required this.status,
    required this.timestamp,
    required this.local,
    this.phrase,
    this.score,
    this.reason,
    this.errorCode,
    this.message,
    this.recovery,
    this.eventId,
    this.generation,
    this.audioReleased = false,
  });

  final String type;
  final WakeWordStatus status;
  final DateTime timestamp;
  final bool local;
  final String? phrase;
  final double? score;
  final String? reason;
  final String? errorCode;
  final String? message;
  final String? recovery;
  final String? eventId;
  final int? generation;
  final bool audioReleased;

  bool get isDetection => type == 'wake_detected';
  bool get isError => type == 'error';

  factory WakeWordEvent.fromMap(Map<Object?, Object?> map) {
    final timestamp = switch (map['timestamp']) {
      int value => DateTime.fromMillisecondsSinceEpoch(value),
      num value => DateTime.fromMillisecondsSinceEpoch(value.toInt()),
      // Missing timestamps must never turn an old/replayed detection fresh.
      _ => DateTime.fromMillisecondsSinceEpoch(0),
    };
    return WakeWordEvent(
      type: map['type']?.toString() ?? 'status',
      status: wakeWordStatusFromWire(map['status']),
      timestamp: timestamp,
      local: map['local'] == true,
      phrase: map['phrase']?.toString(),
      score: (map['score'] as num?)?.toDouble(),
      reason: map['reason']?.toString(),
      errorCode: map['errorCode']?.toString(),
      message: map['message']?.toString(),
      recovery: map['recovery']?.toString(),
      eventId: map['eventId']?.toString(),
      generation: (map['generation'] as num?)?.toInt(),
      audioReleased: map['audioReleased'] == true,
    );
  }
}

class WakeWordOperationResult {
  const WakeWordOperationResult({
    required this.success,
    this.status,
    this.errorCode,
    this.message,
    this.recovery,
    this.audioReleased = false,
    this.generation,
  });

  final bool success;
  final WakeWordStatus? status;
  final String? errorCode;
  final String? message;
  final String? recovery;
  final bool audioReleased;
  final int? generation;

  factory WakeWordOperationResult.fromMap(Map<Object?, Object?> map) {
    return WakeWordOperationResult(
      success: map['success'] == true,
      status: map['status'] == null
          ? null
          : wakeWordStatusFromWire(map['status']),
      errorCode: map['errorCode']?.toString(),
      message: map['message']?.toString(),
      recovery: map['recovery']?.toString(),
      audioReleased: map['audioReleased'] == true,
      generation: (map['generation'] as num?)?.toInt(),
    );
  }
}
